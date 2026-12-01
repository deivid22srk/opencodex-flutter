//! OPENCODEX: logging da biblioteca.
//!
//! Android: `tracing` → logcat (via android_log-sys) — a UI nunca enxerga
//! segredo aqui e o logcat é o único canal de diagnóstico nativo.
//! Outros alvos (testes/desktop): fmt para stderr.

pub fn init(level: &str) {
    use tracing_subscriber::EnvFilter;
    let filter = EnvFilter::try_new(level).unwrap_or_else(|_| EnvFilter::new("info"));

    #[cfg(target_os = "android")]
    {
        // Uma camada que escreve direto no logcat via android_log-sys.
        use std::io::Write;
        struct AndroidLog;
        impl Write for AndroidLog {
            fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
                let text = String::from_utf8_lossy(buf);
                // Uma linha por chamada (fmt layer escreve eventos completos).
                for line in text.lines() {
                    android_log_sys::log(android_log_sys::Priority::Info, "codex_mobile", line);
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
