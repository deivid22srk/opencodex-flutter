# Auditoria inicial — integração nativa do Codex

> Auditoria feita **antes** de qualquer código novo (fase 1), no ambiente de
> trabalho real (Linux x86_64, 2 CPUs, 4 GB RAM, 8 GB disco), sobre o estado de
> `main` (`3688b73`) e do upstream `openai/codex` tag `rust-v0.172.0`
> (`3d86e43b075adeba2193ec5c22ac92f55afd82e6`, 2026-11-23).

## 1. Estado atual do app (o que existe)

### 1.1 Arquitetura em produção

- **UI**: Flutter (Dart SDK ^3.14, Riverpod 3.5, go_router), telas Home/Chat/
  Diff/Terminal/Arquivos/Ambiente/MCP/Settings/X11, design system próprio
  (`lib/design_system/`), i18n própria pt-BR/en (`lib/l10n/app_strings.dart`).
- **Codex**: binário **oficial** `codex app-server` **rust-v0.172.0**
  (musl arm64, ~120 MB) baixado em runtime dos Releases
  (`deivid22srk/OpenCodex`, tag `rootfs-v1`) com SHA-256 fixado em
  `lib/core/runtime/runtime_config.dart` (`codexVersion = '0.172.0'`).
- **Execução**: rootfs Debian arm64 (~70 MB) sob **proot**
  (`libproot.so` + `libproot-loader.so`, `PROOT_NO_SECCOMP=1`,
  `PROOT_TMP_DIR` criado antes de cada start).
  Comando (`ProotTransport.buildCommand`):
  `proot --kill-on-exit --link2symlink -0 -r <rootfs> -b /dev -b /proc -b /sys -w /root/workspace /usr/bin/env -i <env> /usr/local/bin/codex app-server --listen stdio://`
- **Protocolo**: JSONL JSON-RPC por stdin/stdout. Camadas Dart:
  `CodexClient` (chamadas `request/notify`), `wire_types.dart`,
  `TurnStateMachine`, `JsonLineParser` (todos puros e unit-testados).
  A costura de transporte é a interface `ProcessTransport`
  (`lib/core/codex/process_transport.dart`) — **o seam exato que a integração
  nativa precisa substituir**.
- **Segurança de segredos**: chaves ficam em `flutter_secure_storage` e são
  injetadas **só** no ambiente do processo filho
  (`OPENCODEX_PROVIDER_KEY`, `GITHUB_TOKEN` + credential helper de git que só
  expõe o token para github.com). Nada em disco/logs.
- **Decisões documentadas**: D1–D10 em `docs/architecture.md`. Em
  particular **D4 fixa o protocolo em rust-v0.172.0** (paridade validada
  contra o binário oficial) — decisão que a vendorização respeita.

### 1.2 Build e CI

- `minSdk 26`, `targetSdk 28`, ABI única `arm64-v8a` (D1: Android ≥ 29
  bloqueia `execve` em diretórios graváveis do app — o proot é exec'ado do
  `filesDir`).
- CI `.github/workflows/build-apk.yml`: JDK 17, Flutter stable (cache),
  `flutter pub get` → ícones/splash → `flutter analyze --no-fatal-infos` →
  `flutter test` → APK split + universal → verificação de fingerprint
  `apksigner` → artifact; Release em tags `v*`.
  **Gap para a integração nativa**: dispara só em push para `main`/tags —
  precisa ganhar a branch `feat/native-codex-lib`; não tem nenhum passo Rust
  (NDK, toolchain, cargo-ndk, cache de crates).
- **Keystore commitado** (`android/app/opencodex-release.jks`), decisão
  intencional e documentada (senha pública de propósito, fingerprint fixo no
  CI, migration path em `docs/signing.md`). Risco aceito pelo projeto —
  mantido para compatibilidade de atualização, com observação de segurança.

### 1.3 Testes

22 arquivos de teste Dart (parser, turn state machine, reconciliação,
runtime env, downloads, X11, etc.). Nenhum teste toca o Codex real — aceitável
(unit); a verificação ponta a ponta era manual no dispositivo.

## 2. O que está quebrado / falta (para o alvo nativo)

| Gap | Impacto no alvo nativo |
|---|---|
| Codex é **processo externo** fechado | Impossível adaptar execução ao Android; vendorização obrigatória |
| Transporte = processo + pipes | Precisa ser substituído por FFI in-process |
| Sandbox Linux do Codex (Landlock/seccomp/`codex-linux-sandbox`) | Não existe no Android; precisa `cfg(target_os="android")` + proot como fronteira |
| CI sem Rust | `.so` nativa não é construída/empacotada |
| `target/` de Rust, cache, `-Wl,-z,max-page-size=16384` | Ausentes do gradle/CI (alinhamento 16 KB, Android 15+) |
| Binário 0.172.0 em runtime + vendor do mesmo tag | Duplicação temporária aceitável; binário externo será removido na fase 6 |

## 3. O Codex upstream (fonte do vendor)

- Tag **`rust-v0.172.0`** (a mesma que o app já valida — decisão ADR-001);
  commit `3d86e43b075adeba2193ec5c22ac92f55afd82e6`.
- Workspace `codex-rs` com ~120 crates; toolchain fixada **1.99.1**
  (`rust-toolchain.toml`); `Cargo.lock` com 18.704 linhas.
- Dependências de git + `[patch.crates-io]` (crossterm, sqlx,
  tokio-tungstenite/tungstenite, v8) — **um crate externo não herda esses
  patches; a crate ponte precisa redeclarar o bloco** (feito em
  `native/codex_mobile/Cargo.toml`).
- **Ponto de entrada confirmado no código**: `codex-app-server` expõe
  `pub async fn run_main_with_transport_options(...)` com o enum
  `AppServerTransport { Stdio, UnixSocket, WebSocket, Off }`
  (`app-server-transport/src/transport/mod.rs`) e o enum
  `ConnectionOrigin` **já contém a variante `InProcess`** — o transporte
  in-process estava previsto no design upstream. O caminho de menor risco é
  **adicionar a variante `InMemory`** (canais tokio mpsc de strings JSONL) e
  reutilizar `MessageProcessor`/`forward_incoming_message`/
  `serialize_outgoing_message` intactos.
- API direta do `codex-core` (`CodexThread`, `ThreadManager::new`) exige
  montar manualmente 13 dependências internas — muito mais invasivo; descartado
  para o primeiro marco (ADR-002).

## 4. Ambiente de trabalho (real, verificado)

| Ferramenta | Estado no sandbox |
|---|---|
| git 2.47.3 | OK |
| Rust | Instalado (`rustup` minimal); workspace exige 1.99.1 (auto-instalado pelo rustup) |
| Flutter SDK / Android SDK / NDK | **Não instalados — impossível no sandbox** (8 GB de disco; SDK+NDK+deps > 8 GB) → validação local via `cargo check/test` host + CI para o APK |
| gcc/cc | OK (build de `ring` para host funciona) |
| Java 21 | OK |
| Rede GitHub | OK (clone/push/API) |

Consequência honesta: **o build do APK é validado exclusivamente pela CI**
(pedido do prompt, seção 2.4). `flutter analyze`/`flutter test` rodam na CI
em cada push.

## 5. Riscos

1. **Tamanho do vendor**: 123 MB na árvore (commit único, sem histórico) —
   aceitável; CI usa `Swatinem/rust-cache`.
2. **Compilação Android**: primeira build do graph (tokio, reqwest, rustls,
   ring…) para `aarch64-linux-android`; risco de dependência com C não
   portável — mitigado por feature-gates documentados no patch.
3. **Execução de comandos fora do Debian**: o Codex nativo spawna shell no
   host — precisa do `ExecBackend`→proot (fase 4), o ponto mais crítico do
   projeto.
4. **W^X / exec**: a `.so` é carregada do APK (`jniLibs`) — sem restrição
   W^X (não é exec de arquivos do app); o proot continua exec'ado do
   `filesDir`, o que exige manter `targetSdk 28` (D1) — sem mudança.
5. **Alinhamento 16 KB (Android 15+)**: exigido `RUSTFLAGS` com
   `-Wl,-z,max-page-size=16384` no build Rust.
6. **Panics na FFI**: qualquer `panic!` atravessando `extern "C"` aborta o
   app; todas as exportações usam `catch_unwind` e a crate mantém
   `panic = "unwind"` (decisão ADR-004).

## 6. Plano de validação

- Local: `cargo check -p codex-mobile` (host) + `cargo test` (unidades da
  ponte: serde, mapeamento de paths, forwarder de eventos, catch_unwind).
- CI (verdade): `flutter analyze` + `flutter test` + build Rust por ABI +
  APK assinado + fingerprint em **cada push** da branch.
