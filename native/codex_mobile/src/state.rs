//! OPENCODEX: estado global da biblioteca.
//!
//! A `.so` tem exatamente UMA instância do app-server por processo do app.
//! Todos os estados vivem atrás de `OnceLock`/`Mutex` e toda chamada FFI é
//! protegida por `catch_unwind` (ffi.rs) — nenhum `panic` cruza a fronteira.

use std::sync::Mutex;
use std::sync::OnceLock;
use tokio::runtime::Handle;
use tokio::runtime::Runtime;
use tokio::sync::mpsc;

/// Sender das linhas JSONL que o Dart injeta no app-server (client → server).
/// Tomado/dropado no shutdown para drenar a conexão.
pub type IncomingSender = mpsc::Sender<String>;

static RUNTIME: Mutex<Option<Runtime>> = Mutex::new(None);
static RUNTIME_HANDLE: OnceLock<Handle> = OnceLock::new();
static INCOMING: Mutex<Option<IncomingSender>> = Mutex::new(None);

pub fn store_runtime(runtime: Runtime) {
    let _ = RUNTIME_HANDLE.set(runtime.handle().clone());
    *runtime_slot() = Some(runtime);
}

pub fn runtime_slot() -> std::sync::MutexGuard<'static, Option<Runtime>> {
    RUNTIME
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

pub fn handle() -> Option<Handle> {
    RUNTIME_HANDLE.get().cloned()
}

pub fn store_incoming(sender: IncomingSender) {
    *incoming_slot() = Some(sender);
}

/// Clone do Sender de requests para uso em `ocx_send` (peek sem tomar).
/// `None` enquanto o transporte in-memory não estiver pronto.
pub fn incoming_clone() -> Option<IncomingSender> {
    incoming_slot().clone()
}

pub fn take_incoming() -> Option<IncomingSender> {
    incoming_slot().take()
}

fn incoming_slot() -> std::sync::MutexGuard<'static, Option<IncomingSender>> {
    INCOMING
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// Encerra o runtime tokio (graceful, com prazo). Só é chamado de fora do
/// runtime (thread Dart) — `shutdown_timeout` exige que nenhuma thread do
/// runtime o invoque.
pub fn shutdown_runtime(deadline: std::time::Duration) {
    if let Some(runtime) = runtime_slot().take() {
        runtime.shutdown_timeout(deadline);
    }
}

pub fn is_running() -> bool {
    runtime_slot().is_some()
}

#[cfg(test)]
mod state_tests {
    use super::*;

    #[test]
    fn runtime_lifecycle_roundtrip() {
        assert!(!is_running());
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .expect("runtime builds");
        store_runtime(runtime);
        assert!(is_running());
        assert!(handle().is_some());
        let (tx, _rx) = mpsc::channel::<String>(4);
        store_incoming(tx);
        assert!(incoming_clone().is_some());
        assert!(take_incoming().is_some());
        assert!(take_incoming().is_none(), "single-use");
        assert!(incoming_clone().is_none(), "canal encerrado no shutdown");
        shutdown_runtime(std::time::Duration::from_millis(100));
        assert!(!is_running());
    }
}
