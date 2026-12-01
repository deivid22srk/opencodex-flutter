//! OPENCODEX: logging da biblioteca.
//!
//! Android: `tracing` → logcat (via android_log-sys `__android_log_write`) —
//! a UI nunca enxerga segredo aqui e o logcat é o único canal de diagnóstico
//! nativo. Outros alvos (testes/desktop): fmt para stderr.

pub fn init(level: &str) {
    use tracing_subscriber::EnvFilter;
    let filter = EnvFilter::try_new(level).unwrap_or_else(|_| EnvFilter::new("info"));

    #[cfg(target_os = "android")]
    {
        use std::io::Write;
        const ANDROID_LOG_INFO: std::ffi::c_int = 4;
        const TAG: &std::ffi::CStr = c"codex_mobile";
        struct AndroidLog;
        impl Write for AndroidLog {
            fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
                let text = String::from_utf8_lossy(buf);
                // Uma linha por chamada (fmt layer escreve eventos completos).
                for line in text.lines() {
                    let msg = std::ffi::CString::new(line).unwrap_or_default();
                    unsafe {
                        android_log_sys::__android_log_write(
                            ANDROID_LOG_INFO,
                            TAG.as_ptr(),
                            msg.as_ptr(),
                        );
                    }
                }
                Ok(buf.len())
            }
            fn flush(&mut self) -> std::io::Result<()> {
                Ok(())
            }
        }
        let _ = tracing_subscriber::fmt()
            .with_env_filter(filter)
            .with_writer(|| AndroidLog)
            .with_ansi(false)
            .without_time()
            .try_init();
        tracing::info!("codex-mobile logging → logcat (level={level})");
    }

    #[cfg(not(target_os = "android"))]
    {
        let _ = tracing_subscriber::fmt()
            .with_env_filter(filter)
            .with_ansi(false)
            .with_writer(std::io::stderr)
            .try_init();
        tracing::info!("codex-mobile logging → stderr (level={level})");
    }
}
