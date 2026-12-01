//! libcodex_mobile — Codex app-server embutido in-process para o
//! OpenCodex Flutter (Android).
//!
//! Arquitetura: ver `docs/ARCHITECTURE.md` (ADRs 001–009) no projeto host.
//! - `ffi`: ABI C mínima (`ocx_version`, `ocx_init`, `ocx_send`,
//!   `ocx_shutdown`, `ocx_free`), todas com `catch_unwind`;
//! - `dart_api`: Dart API DL (post de strings JSONL por `Dart_Port`);
//! - `state`: runtime tokio único + canais;
//! - `config`: JSON de init (env com whitelist; segredos nunca em disco);
//! - `logging`: tracing → logcat (Android) / stderr (host).

// OPENCODEX: o layout de futures do app-server (message_processor) precisa
// de mais profundidade de queries no alvo Android (aarch64) — 512 dá folga.
#![recursion_limit = "512"]

pub mod config;
pub mod dart_api;
pub mod ffi;
pub mod logging;
pub mod state;
