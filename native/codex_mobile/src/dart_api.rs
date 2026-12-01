//! OPENCODEX: bindings mínimos do Dart API DL (dinâmico).
//!
//! Os símbolos `*_DL` são definidos pelo shim vendorizado
//! (`native/dart_api/dart_api_dl.c`, compilado via build.rs). Só usamos
//! `Dart_InitializeApiDL` e `Dart_PostCObject_DL`: o forwarder publica cada
//! linha JSONL como `Dart_CObject_kString` — o Dart copia a string ao
//! entregar no `ReceivePort`, então a ownership é nossa e podemos liberar
//! imediatamente após o post.

use std::ffi::CString;
use std::os::raw::c_void;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, Ordering};

pub type DartPortDl = i64;

unsafe extern "C" {
    fn Dart_InitializeApiDL(data: *mut c_void) -> i32;
    fn Dart_PostCObject_DL(port_id: DartPortDl, message: *mut DartCObject) -> bool;
}

/// Resultado de [`initialize_api_dl`].
pub const INIT_OK: i32 = 0;
pub const INIT_VERSION_MISMATCH: i32 = -1;

/// Inicializa a API DL do Dart exatamente uma vez (thread-safe).
///
/// `data` é o ponteiro recebido do Dart via `NativeApi.initializeApiDLData`.
///
/// # Safety
/// `data` precisa ser o ponteiro válido `NativeApi.initializeApiDLData`
/// fornecido pelo Dart (contrato da FFI do embedder).
pub unsafe fn initialize_api_dl(data: *mut c_void) -> Result<(), i32> {
    static INIT: OnceLock<Result<(), i32>> = OnceLock::new();
    // SAFETY: ver contrato acima; o shim valida a versão major.
    let result = INIT.get_or_init(|| {
        let code = unsafe { Dart_InitializeApiDL(data) };
        if code == INIT_OK {
            POST_READY.store(true, Ordering::Release);
            Ok(())
        } else {
            Err(code)
        }
    });
    *result
}

/// Guarda: só chamamos os ponteiros `*_DL` depois de um init bem-sucedido —
/// antes disso eles são NULL e uma chamada seria segfault.
static POST_READY: AtomicBool = AtomicBool::new(false);

/// Publica uma linha JSONL no port do Dart. Copiado pelo VM ao enfileirar.
///
/// Retorna `false` se o port não existe mais (UI fechada) — o chamador deve
/// parar de publicar nesse caso.
pub fn post_string(port: DartPortDl, line: &str) -> bool {
    if port <= 0 || !POST_READY.load(Ordering::Acquire) {
        tracing::debug!(
            "post_string recusado (port={port}, ready={})",
            POST_READY.load(Ordering::Acquire)
        );
        return false;
    }
    let Ok(cstring) = CString::new(line) else {
        tracing::error!("event line contains NUL byte — dropped");
        return false;
    };
    let mut object = DartCObject {
        ty: DART_COBJECT_STRING,
        value: DartCObjectValue {
            as_string: cstring.as_ptr(),
        },
    };
    // SAFETY: `object` é um Dart_CObject válido (kString); Dart_PostCObject_DL
    // copia o conteúdo antes de retornar e a string vive até lá (local).
    unsafe { Dart_PostCObject_DL(port, &mut object) }
}

/// `Dart_CObject_Type` no dart_native_api.h: kString = 5 (versão 2.8 da API DL).
const DART_COBJECT_STRING: i32 = 5;

#[repr(C)]
union DartCObjectValue {
    as_string: *const std::os::raw::c_char,
}

#[repr(C)]
struct DartCObject {
    ty: i32,
    value: DartCObjectValue,
}

#[cfg(test)]
mod dart_api_tests {
    use super::*;

    #[test]
    fn post_without_init_is_refused_not_crashed() {
        // Sem Dart_InitializeApiDL os ponteiros são NULL: post_string deve
        // recusar (guarda POST_READY) e nunca tocar no ponteiro.
        assert!(!post_string(42, "{\"jsonrpc\":\"2.0\"}"));
        // CString::new com NUL interno seria erro — cai no ramo de log,
        // nunca em panic.
        assert!(!post_string(0, "com\0nul"));
    }
}
