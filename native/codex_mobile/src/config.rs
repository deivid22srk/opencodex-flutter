//! OPENCODEX: configuração de inicialização da biblioteca (JSON vindo do Dart).
//!
//! Segredos NÃO entram aqui por caminho de disco: o Dart lê
//! `flutter_secure_storage` e passa as chaves no mapa `env` — que é aplicado
//! como variáveis de processo (o mesmo domínio de confiança do desenho
//! anterior, onde elas existiam só no ambiente do processo filho; D6).

use serde::Deserialize;
use std::collections::HashMap;

/// Config JSON aceito por `ocx_init`:
///
/// ```json
/// {
///   "codex_home": "/path/app/codex-home",     // CODEX_HOME do Codex nativo
///   "workspace_host": "/path/app/rootfs/root/workspace",  // cwd do processo
///   "log_level": "info",                       // trace|debug|info|warn|error
///   "env": { "OPENAI_API_KEY": "...", "GITHUB_TOKEN": "..." }
/// }
/// ```
#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct OcInitConfig {
    pub codex_home: String,
    pub workspace_host: String,
    #[serde(default = "default_log_level")]
    pub log_level: String,
    #[serde(default)]
    pub env: HashMap<String, String>,
}

fn default_log_level() -> String {
    "info".to_string()
}

/// Env keys permitidas no mapa `env`. Whitelist explícita: nada de
/// LD_PRELOAD/RUST_BACKLOG/afins vindo do Dart.
const ALLOWED_ENV_KEYS: &[&str] = &[
    "OPENAI_API_KEY",
    "OPENCODEX_PROVIDER_KEY",
    "GITHUB_TOKEN",
    "HTTP_PROXY",
    "HTTPS_PROXY",
    "NO_PROXY",
    "http_proxy",
    "https_proxy",
    "no_proxy",
    // OPENCODEX: ExecBackend → Debian/proot (core/src/ocx_debian.rs, ADR-006).
    "OCX_DEBIAN_ROOTFS",
    "OCX_PROOT",
    "OCX_PROOT_LOADER",
    "OCX_PROOT_TMP_DIR",
    "OCX_WORKSPACE_GUEST",
];

/// Variáveis de processo definidas a partir do config. Retorna as chaves
/// efetivamente aplicadas (para log sem valor — nunca logar segredo).
pub fn apply_env(env: &HashMap<String, String>) -> Vec<String> {
    let mut applied = Vec::new();
    for (key, value) in env {
        if ALLOWED_ENV_KEYS.contains(&key.as_str()) && !value.is_empty() {
            // SAFETY (edition 2024): chamado uma única vez em ocx_init,
            // antes de qualquer thread do runtime ser criada.
            unsafe { std::env::set_var(key, value) };
            applied.push(key.clone());
        }
    }
    applied
}

#[cfg(test)]
mod config_tests {
    use super::*;

    #[test]
    fn parses_minimal_config() {
        let cfg: OcInitConfig =
            serde_json::from_str(r#"{"codex_home":"/tmp/ch","workspace_host":"/tmp/ws"}"#)
                .expect("minimal config parses");
        assert_eq!(cfg.codex_home, "/tmp/ch");
        assert_eq!(cfg.log_level, "info");
        assert!(cfg.env.is_empty());
    }

    #[test]
    fn parses_env_map() {
        let cfg: OcInitConfig = serde_json::from_str(
            r#"{"codex_home":"/tmp/ch","workspace_host":"/tmp/ws","log_level":"debug","env":{"OPENAI_API_KEY":"sk-test"}}"#,
        )
        .expect("config with env parses");
        assert_eq!(cfg.log_level, "debug");
        assert_eq!(
            cfg.env.get("OPENAI_API_KEY").map(String::as_str),
            Some("sk-test")
        );
    }

    #[test]
    fn rejects_unknown_root_fields() {
        let result: Result<OcInitConfig, _> =
            serde_json::from_str(r#"{"codex_home":"/a","workspace_host":"/b","evil":"x"}"#);
        assert!(result.is_err(), "campos desconhecidos devem ser rejeitados");
    }
}
