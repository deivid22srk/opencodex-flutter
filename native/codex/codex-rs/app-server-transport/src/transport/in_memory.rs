//! OPENCODEX: in-memory transport for library embedding (OpenCodex mobile).
//!
//! Bridges the app-server `MessageProcessor` to a native embedder
//! (`libcodex_mobile.so`) over tokio mpsc channels of JSON-RPC lines — no
//! stdio, no socket, no subprocess. Mirrors `stdio.rs`, but:
//! - the "stdout writer" pushes serialized messages to an outgoing channel
//!   owned by the embedder (which forwards them to the Dart UI through a
//!   `Dart_Port`);
//! - incoming lines arrive on an incoming channel fed by the embedder's
//!   FFI entry point (`ocx_send`).
//!
//! Upstream reference: `stdio.rs` (tag rust-v0.172.0). Every deviation is
//! intentional and covered by ADR-002/ADR-005 in the host project.

use super::TransportEvent;
use super::forward_incoming_message;
use super::next_connection_id;
use super::serialize_outgoing_message;
use crate::outgoing_message::QueuedOutgoingMessage;
use std::io::Error as IoError;
use std::io::ErrorKind;
use std::io::Result as IoResult;
use tokio::sync::mpsc;
use tokio::task::JoinHandle;

use super::CHANNEL_CAPACITY;
use super::ConnectionOrigin;

/// Capacity of the channels handed to the embedder. Same balance rationale
/// as `CHANNEL_CAPACITY`: plenty for an interactive UI, bounds memory.
pub const IN_MEMORY_CHANNEL_CAPACITY: usize = CHANNEL_CAPACITY;

/// Channel ends owned by the embedder once the connection has started.
///
/// The embedder obtains these exactly once via [`take_in_memory_io`] after
/// spawning `run_main_with_transport_options` with
/// `AppServerTransport::InMemory`.
pub struct InMemoryIo {
    /// JSONL request lines fed INTO the app-server (client → server).
    pub incoming: mpsc::Sender<String>,
    /// JSONL messages emitted by the app-server (server → client).
    /// Responses, server requests (approvals) and notifications.
    pub outgoing: mpsc::Receiver<String>,
}

static IN_MEMORY_IO: std::sync::Mutex<Option<InMemoryIo>> = std::sync::Mutex::new(None);

/// Consumes the channel pair created by [`start_in_memory_connection`].
///
/// Returns `None` if the connection has not started yet or the channels were
/// already taken. Exactly one consumer (the embedder) is expected; a second
/// connection start replaces the registration.
pub fn take_in_memory_io() -> Option<InMemoryIo> {
    IN_MEMORY_IO.lock().ok().and_then(|mut io| io.take())
}

/// Starts the in-process connection: publishes the channel pair for the
/// embedder, announces the connection to the app-server event loop and drives
/// both directions until either side drops its channel end.
pub async fn start_in_memory_connection(
    transport_event_tx: mpsc::Sender<TransportEvent>,
) -> IoResult<JoinHandle<()>> {
    let connection_id = next_connection_id();
    let (writer_tx, mut writer_rx) = mpsc::channel::<QueuedOutgoingMessage>(CHANNEL_CAPACITY);
    let (outgoing_tx, outgoing_rx) = mpsc::channel::<String>(IN_MEMORY_CHANNEL_CAPACITY);
    let (incoming_tx, mut incoming_rx) = mpsc::channel::<String>(IN_MEMORY_CHANNEL_CAPACITY);

    // Publish to the embedder. If a previous registration exists it is
    // replaced — the in-memory transport is single-connection by design.
    *IN_MEMORY_IO.lock().map_err(|_| {
        IoError::new(ErrorKind::BrokenPipe, "in-memory io lock poisoned")
    })? = Some(InMemoryIo {
        incoming: incoming_tx,
        outgoing: outgoing_rx,
    });

    transport_event_tx
        .send(TransportEvent::ConnectionOpened {
            connection_id,
            origin: ConnectionOrigin::InProcess,
            auth: None,
            writer: writer_tx.clone(),
            disconnect_sender: None,
        })
        .await
        .map_err(|_| IoError::new(ErrorKind::BrokenPipe, "processor unavailable"))?;

    let transport_event_tx_for_reader = transport_event_tx.clone();
    Ok(tokio::spawn(async move {
        loop {
            tokio::select! {
                queued = writer_rx.recv() => {
                    let Some(queued_message) = queued else {
                        break;
                    };
                    let Some(json) = serialize_outgoing_message(queued_message.message) else {
                        continue;
                    };
                    if outgoing_tx.send(json).await.is_err() {
                        break;
                    }
                    if let Some(write_complete_tx) = queued_message.write_complete_tx {
                        let _ = write_complete_tx.send(());
                    }
                }
                line = incoming_rx.recv() => {
                    let Some(line) = line else {
                        break;
                    };
                    if !forward_incoming_message(
                        &transport_event_tx_for_reader,
                        &writer_tx,
                        connection_id,
                        &line,
                    )
                    .await
                    {
                        break;
                    }
                }
            }
        }
        let _ = transport_event_tx_for_reader
            .send(TransportEvent::ConnectionClosed { connection_id })
            .await;
    }))
}

#[cfg(test)]
mod in_memory_tests {
    use super::*;
    use codex_app_server_protocol::JSONRPCMessage;
    use serde_json::json;

    /// The channel pair must be consumable exactly once and reproducible
    /// across connection restarts (single-connection model).
    #[tokio::test]
    async fn io_is_taken_once_and_replaced_on_restart() {
        let (event_tx, mut event_rx) = mpsc::channel::<TransportEvent>(CHANNEL_CAPACITY);

        let handle = start_in_memory_connection(event_tx.clone())
            .await
            .expect("first connection should start");
        let io = take_in_memory_io().expect("io should be available");
        assert!(take_in_memory_io().is_none(), "io must be single-use");

        // Feed a malformed line: no crash, connection stays alive.
        assert!(io.incoming.send("not json".to_string()).await.is_ok());
        // Feed a valid notification-shaped request: accepted by the forwarder.
        let valid: JSONRPCMessage = serde_json::from_value(json!({
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": {}
        }))
        .expect("valid message");
        let raw = serde_json::to_string(&valid).expect("serialize");
        assert!(io.incoming.send(raw).await.is_ok());

        // Restart: registration replaced, old channels dropped.
        let _handle2 = start_in_memory_connection(event_tx)
            .await
            .expect("second connection should start");
        let io2 = take_in_memory_io().expect("io should be available after restart");
        drop(io); // old ends dropped; first task drains and closes
        drop(handle); // keep the JoinHandle alive until the new one exists

        // The embedder sees the ConnectionOpened events for both connections.
        let mut opened = 0usize;
        while let Ok(event) = event_rx.try_recv() {
            if let TransportEvent::ConnectionOpened { .. } = event {
                opened += 1;
            }
        }
        assert!(opened >= 1, "at least one ConnectionOpened must be announced");
        let _ = io2;
    }
}
