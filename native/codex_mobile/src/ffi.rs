//! OPENCODEX: fronteira FFI C mínima (ABI estável) para o Dart.
//!
//! Regras de segurança (ADR-004):
//! - nenhuma struct Rust cruza a fronteira (só strings C + inteiros);
//! - TODA exportação é envolta em `catch_unwind` — um panic dentro do Codex
//!   vira código de erro, nunca abort do processo;
//! - `panic = "unwind"` é mantido de propósito (Cargo.toml);
//! - eventos são entregues por `Dart_Port` de uma task do runtime — a UI
//!   nunca é bloqueada pela biblioteca;
//! - strings devolvidas ao Dart (versão) são liberadas via `ocx_free`.

use crate::dart_api;
use crate::state;
use codex_app_server::AppServerTransport;
use codex_app_server::run_main_with_transport_options;
use codex_app_server_transport::take_in_memory_io;
use codex_arg0::Arg0DispatchPaths;
use codex_config::LoaderOverrides;
use codex_protocol::protocol::SessionSource;
use codex_utils_cli::CliConfigOverrides;
use codex_websocket_auth::WebsocketAuthSettings;
use std::ffi::CStr;
use std::ffi::CString;
use std::os::raw::c_char;
use std::panic::AssertUnwindSafe;
use std::time::Duration;

pub const OCX_OK: i32 = 0;
pub const OCX_ERR_BAD_ARGS: i32 = -1;
pub const OCX_ERR_PANIC: i32 = -2;
pub const OCX_ERR_STATE: i32 = -3;
pub const OCX_ERR_SEND: i32 = -4;

/// Prazo para o watcher achar o transporte in-memory após o spawn do
/// app-server (config load + startup em device pode levar alguns segundos).
const IO_WAIT_TIMEOUT: Duration = Duration::from_secs(30);

/// Versão da biblioteca + origem vendorizada (não mudar formato — o Dart
/// mostra e testa contra o prefixo).
pub const OCX_VERSION: &str = concat!(
    "opencodex-native/",
    env!("CARGO_PKG_VERSION"),
    " codex/",
    "0.172.0"
);

/// strings C seguras a partir de ponteiro recebido do Dart.
unsafe fn cstr<'a>(ptr: *const c_char) -> Result<&'a str, i32> {
    if ptr.is_null() {
        return Err(OCX_ERR_BAD_ARGS);
    }
    // SAFETY: ponteiro recebido do Dart aponta para uma string NUL-terminada
    // criada pelo próprio Dart (Pointer.toNativeUtf8) — contrato da FFI.
    let cstring = unsafe { CStr::from_ptr(ptr) };
    cstring.to_str().map_err(|_| OCX_ERR_BAD_ARGS)
}

#[unsafe(no_mangle)]
pub extern "C" fn ocx_version() -> *mut c_char {
    catch(|| CString::new(OCX_VERSION).map_or(std::ptr::null_mut(), CString::into_raw))
        .unwrap_or(std::ptr::null_mut())
}

/// Libera strings devolvidas por `ocx_version`.
///
/// # Safety
/// `ptr` precisa ter sido retornado por `ocx_version` e não liberado antes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ocx_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        // SAFETY: ponteiro devolvido por ocx_version (contrato da FFI).
        drop(unsafe { CString::from_raw(ptr) });
    }
}

/// Inicializa a biblioteca: runtime tokio, env/config, app-server in-process
/// e o forwarder de eventos para o port do Dart.
///
/// - `config_json`: JSON de [`crate::config::OcInitConfig`];
/// - `port`: `ReceivePort.sendPort` do Dart (recebe linhas JSONL como string);
/// - `api_dl`: `NativeApi.initializeApiDLData` (inicializa a API DL).
#[unsafe(no_mangle)]
pub extern "C" fn ocx_init(
    config_json: *const c_char,
    port: i64,
    api_dl: *mut std::os::raw::c_void,
) -> i32 {
    catch(|| ocx_init_inner(config_json, port, api_dl)).unwrap_or(OCX_ERR_PANIC)
}

fn ocx_init_inner(config_json: *const c_char, port: i64, api_dl: *mut std::os::raw::c_void) -> i32 {
    if state::is_running() {
        tracing::warn!("ocx_init chamado com runtime já ativo — rejeitado");
        return OCX_ERR_STATE;
    }
    if port <= 0 {
        return OCX_ERR_BAD_ARGS;
    }
    // SAFETY: api_dl é o ponteiro NativeApi.initializeApiDLData do Dart.
    if unsafe { dart_api::initialize_api_dl(api_dl) }.is_err() {
        tracing::error!("Dart API DL versão incompatível");
        return OCX_ERR_BAD_ARGS;
    }

    let Ok(config) = unsafe { cstr(config_json) }.and_then(|raw| {
        serde_json::from_str::<crate::config::OcInitConfig>(raw).map_err(|_| OCX_ERR_BAD_ARGS)
    }) else {
        return OCX_ERR_BAD_ARGS;
    };

    crate::logging::init(&config.log_level);
    tracing::info!(version = OCX_VERSION, "ocx_init");

    // Aplicar env (whitelist) ANTES de criar threads do runtime (edition 2024).
    let applied = crate::config::apply_env(&config.env);
    tracing::info!(?applied, "env aplicado (valores omitidos)");

    // CODEX_HOME controla onde o Codex guarda auth/sessions/history.
    // SAFETY: mesma janela de single-thread acima.
    unsafe { std::env::set_var("CODEX_HOME", &config.codex_home) };
    if let Err(err) = std::fs::create_dir_all(&config.codex_home) {
        tracing::error!(codex_home = %config.codex_home, %err, "CODEX_HOME não criável");
        return OCX_ERR_BAD_ARGS;
    }
    // O projeto do agente = workspace do Debian visto do host (mesmo FS).
    if let Err(err) = std::env::set_current_dir(&config.workspace_host) {
        tracing::error!(cwd = %config.workspace_host, %err, "workspace_host inacessível");
        return OCX_ERR_BAD_ARGS;
    }

    // Runtime tokio único da biblioteca.
    let runtime = match tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .thread_name("codex-mobile")
        .build()
    {
        Ok(runtime) => runtime,
        Err(err) => {
            tracing::error!(%err, "runtime tokio falhou");
            return OCX_ERR_STATE;
        }
    };
    state::store_runtime(runtime);
    let Some(handle) = state::handle() else {
        return OCX_ERR_STATE;
    };

    // App-server in-process com transporte InMemory (ADR-002/ADR-005).
    handle.spawn(async move {
        let options = codex_app_server::AppServerRuntimeOptions {
            // Sem handler de sinais: não somos processo de CLI.
            install_shutdown_signal_handler: false,
            ..Default::default()
        };
        match run_main_with_transport_options(
            Arg0DispatchPaths::default(),
            CliConfigOverrides::default(),
            LoaderOverrides::default(),
            /* strict_config */ false,
            /* default_analytics_enabled */ false,
            AppServerTransport::InMemory,
            SessionSource::Custom("OpenCodexMobile".to_string()),
            WebsocketAuthSettings::default(),
            options,
        )
        .await
        {
            Ok(exit) => tracing::info!(?exit, "app-server finalizado"),
            Err(err) => tracing::error!(%err, "app-server terminou com erro"),
        }
    });

    // Watcher: publica os canais InMemory para o Dart e liga o forwarder.
    handle.spawn(async move {
        let deadline = tokio::time::Instant::now() + IO_WAIT_TIMEOUT;
        let mut io = None;
        while tokio::time::Instant::now() < deadline {
            if let Some(channels) = take_in_memory_io() {
                io = Some(channels);
                break;
            }
            tokio::time::sleep(Duration::from_millis(50)).await;
        }
        let Some(mut channels) = io else {
            tracing::error!("transporte in-memory não disponível em {IO_WAIT_TIMEOUT:?}");
            return;
        };
        state::store_incoming(channels.incoming);
        tracing::info!("transporte in-memory ativo — forwarder iniciado");
        while let Some(line) = channels.outgoing.recv().await {
            if !dart_api::post_string(port, &line) {
                // UI fechada ou port inválido: drena e encerra o forwarder.
                tracing::warn!("port do Dart indisponível — forwarder encerrado");
                break;
            }
        }
    });

    OCX_OK
}

/// Envia uma linha JSONL (request) do Dart para o app-server.
///
/// Chamado da thread de UI do Dart — **nunca** de dentro do runtime Rust
/// (usa `blocking_send`). Não bloqueia mais do que a fila comportar.
#[unsafe(no_mangle)]
pub extern "C" fn ocx_send(line: *const c_char) -> i32 {
    catch(|| ocx_send_inner(line)).unwrap_or(OCX_ERR_PANIC)
}

fn ocx_send_inner(line: *const c_char) -> i32 {
    let Some(incoming) = state::incoming_clone() else {
        tracing::warn!("ocx_send antes de ocx_init/transporte pronto");
        return OCX_ERR_STATE;
    };
    let Ok(text) = (unsafe { cstr(line) }) else {
        return OCX_ERR_BAD_ARGS;
    };
    if text.trim().is_empty() {
        return OCX_ERR_BAD_ARGS;
    }
    match incoming.try_send(text.to_string()) {
        Ok(()) => OCX_OK,
        Err(tokio::sync::mpsc::error::TrySendError::Full(_)) => {
            tracing::warn!("fila de requests cheia — linha descartada");
            OCX_ERR_SEND
        }
        Err(tokio::sync::mpsc::error::TrySendError::Closed(_)) => {
            tracing::warn!("canal de requests fechado");
            OCX_ERR_STATE
        }
    }
}

/// Desliga a biblioteca: drena o canal de requests e encerra o runtime.
/// Chamado da thread Dart (fora do runtime).
#[unsafe(no_mangle)]
pub extern "C" fn ocx_shutdown() -> i32 {
    catch(|| {
        drop(state::take_incoming());
        state::shutdown_runtime(Duration::from_secs(5));
        tracing::info!("ocx_shutdown concluído");
        OCX_OK
    })
    .unwrap_or(OCX_ERR_PANIC)
}

/// Executa `f` capturando panics (fronteira FFI). `AssertUnwindSafe` é
/// correto aqui: não há invariantes trans-fronteira para violar.
fn catch<T, F: FnOnce() -> T>(f: F) -> Option<T> {
    std::panic::catch_unwind(AssertUnwindSafe(f)).ok()
}

#[cfg(test)]
mod ffi_tests {
    use super::*;

    #[test]
    fn version_string_roundtrips() {
        let ptr = ocx_version();
        assert!(!ptr.is_null());
        // SAFETY: ponteiro recém-criado por ocx_version.
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().expect("utf8");
        assert!(text.starts_with("opencodex-native/"), "{text}");
        assert!(text.contains("codex/0.172.0"), "{text}");
        // SAFETY: mesma string devolvida acima.
        unsafe { ocx_free(ptr) };
    }

    #[test]
    fn bad_args_are_errors_not_panics() {
        assert_eq!(
            catch(|| ocx_send_inner(std::ptr::null())),
            Some(OCX_ERR_STATE)
        );
        // Sem init: send devolve OCX_ERR_STATE (nunca panic).
        assert_eq!(ocx_send(std::ptr::null()), OCX_ERR_STATE);
        // shutdown sem init é no-op seguro.
        assert_eq!(ocx_shutdown(), OCX_OK);
    }
}
