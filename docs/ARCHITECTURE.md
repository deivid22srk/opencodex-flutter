# Arquitetura — integração nativa do Codex

Este documento registra as decisões da integração nativa (formato ADR
curto). As decisões D1–D10 herdadas da arquitetura anterior permanecem em
 vigor no que não conflitar; conflitos são marcados aqui.

## Visão alvo

```
┌──────────────────────── App Android (Flutter) ────────────────────────┐
│  UI Flutter (Dart)                                                    │
│      │  FFI (dart:ffi) + Dart_Port — eventos JSONL em streaming       │
│  libcodex_mobile.so  (crate codex-mobile, cargo-ndk, jniLibs/<abi>)   │
│      └─ Codex vendorizado (native/codex): app-server in-process       │
│            │  MessageProcessor (handlers: threads, turnos, approvals) │
│            │  ExecBackend (patch OPENCODEX)                           │
│            ▼                                                          │
│  Debian (rootfs sob proot — inalterado) ── apt, git, bash, python…    │
└───────────────────────────────────────────────────────────────────────┘
```

- O **app-server do Codex passa a rodar dentro do processo do app**
  (`.so` carregada do APK), dirigido por canais tokio mpsc — **sem processo
  filho, sem socket, sem stdio**: os únicos transportes sobreviventes no
  caminho principal são FFI + canais de memória.
- O **protocolo JSONL não muda** (D4 mantido): o Dart continua falando
  exatamente as mesmas mensagens `initialize`, `newThread`, `sendUserTurn`,
  `applyPatchApproval`… — só o transporte troca (ADR-005).
- O **Debian continua sendo o ambiente de execução dos comandos** do agente
  (shell, `apply_patch`, leitura/escrita de arquivos): o spawn é interceptado
  pelo `ExecBackend` e redirecionado ao proot existente (ADR-006).

## Decisões (ADRs)

### ADR-001 — Vendorizar a tag `rust-v0.172.0` (sem histórico)

- **Contexto**: o app fala protocolo validado do app-server 0.172.0 (D4);
  o HEAD upstream (0.174.0-alpha.9) mudou muito (mais crates, protocolo
  experimental).
- **Opções**: HEAD master; tag 0.172.0; submódulo de fork.
- **Escolha**: snapshot sem histórico da tag `rust-v0.172.0`
  (`3d86e43b075adeba2193ec5c22ac92f55afd82e6`) em `native/codex/`.
- **Motivo**: paridade de protocolo já validada (menor risco Dart), árvore
  de build menor, patches nossos controláveis (`// OPENCODEX:` +
  `[codex-patch]`), atualização documentada em
  `native/CODEX_UPSTREAM.md`.

### ADR-002 — Ponto de entrada: `codex-app-server` embarcado, não `codex-core` cru

- **Contexto**: criar/retomar sessão, aprovações, histórico, forks, MCP —
  tudo já implementado no `MessageProcessor` do app-server.
- **Opções**: (a) usar `codex-core` direto (`ThreadManager::new` exige
  montar 13 dependências internas e reimplementar o mapeamento evento→UI);
  (b) embutir o app-server com um transporte nosso.
- **Escolha**: (b). Patch `[codex-patch]` adiciona
  `AppServerTransport::InMemory` e `start_in_memory_connection` em
  `app-server-transport` (canais `mpsc<String>` de linhas JSONL +
  `ConnectionOrigin::InProcess`, que já existia upstream).
- **Motivo**: 100% dos handlers (threads/turnos/aprovações/MCP/config) são
  reutilizados sem tocar neles; o Dart mantém `CodexClient`,
  `TurnStateMachine` e reconciliação intactos; a superfície de patch é
  ~150 linhas.

### ADR-003 — Snapshot vendorizado em vez de submódulo

- Ver `native/CODEX_UPSTREAM.md` (seção "Alternativa considerada").
- **Motivo**: CI sem init de submódulo; commits nossos vivem no próprio
  repositório; rebase guiado pelos marcadores `// OPENCODEX:`.

### ADR-004 — FFI C mínima + JSONL; `catch_unwind`; `panic = unwind`

- **Contexto**: ponte Dart↔Rust. `flutter_rust_bridge` adiciona codegen e
  complexidade de versões; o protocolo já é JSONL.
- **Opções**: (a) ABI C + JSONL + `Dart_Port` (NativePort); (b)
  flutter_rust_bridge com streams.
- **Escolha**: (a). Exportações `#[no_mangle] extern "C"` (todas com
  `catch_unwind` → código de erro; nenhuma struct Rust cruza a fronteira):
  `ocx_version`, `ocx_init`, `ocx_send`, `ocx_shutdown`, `ocx_free`.
  Eventos chegam ao Dart por `Dart_PostCObject_DL` (string JSONL) no port
  registrado no `ocx_init`.
- **Motivo**: o esquema das mensagens já é JSON (D4) — FFI JSONL é o
  transporte de menor atrito; sem codegen; ownership explícito
  (`ocx_free`); `panic = "unwind"` **mantido de propósito** porque
  `catch_unwind` é a guarda da fronteira — `panic = "abort"` anularia essa
  proteção (e `panic!` na FFI derrubaria o app).
- **Requisitos atendidos**: eventos nunca bloqueiam a UI (forwarder roda no
  runtime tokio da `.so`, publica por port; o Dart consome por stream);
  cancelamento via `ocx_shutdown` (token cooperativo).

### ADR-005 — Protocolo JSONL do app-server permanece (só o transporte muda)

- **Contexto**: rubrica exige "sem servidor RPC no caminho principal".
- **Esclarecimento**: JSON-RPC aqui é **esquema de mensagens**, não
  servidor — não há processo, socket, stdio ou porta; as mensagens
  atravessam memória (FFI/canais). É exatamente o que o prompt recomenda
  ("reaproveitar os tipos de protocolo do Codex como schema das mensagens;
  só o transporte muda, de RPC para in-process").
- **Escolha**: manter wire types (D4) e trocar `ProotTransport` por
  `NativeTransport implements ProcessTransport` (mesma interface Dart,
  outra implementação).
- **Motivo**: mudança Dart ~1 arquivo + wiring; zero risco de regressão de
  protocolo; rollback trivial.

### ADR-006 — `ExecBackend`: comandos do agente executam no Debian via proot

- **Contexto**: o Codex nativo roda no host Android; shell/`apply_patch`/
  leitura de arquivos precisam enxergar o mesmo FS que o Debian (é a razão
  de o Codex poder executar o que quiser — apt, git, python…).
- **Escolha**: patch `[codex-patch]` no fork introduz `ExecBackend` (trait)
  com duas implementações: `HostExec` (default Unix) e
  `DebianProotExec` (Android). No Android o backend padrão envolve cada
  comando: `proot --kill-on-exit --link2symlink -0 -r $OCX_DEBIAN_ROOTFS
  -b /dev -b /proc -b /sys -w <cwd> /usr/bin/env -i <env> /bin/bash -lc <cmd>`
  — o mesmo mecanismo validado do app (`ProotTransport.buildCommand`),
  com `PROOT_TMP_DIR`, `PROOT_NO_SECCOMP=1`, `PATH`/`HOME`/locale
  preservados e DNS herdado (`/etc/resolv.conf` do rootfs).
- **Mapeamento de paths**: única fonte em
  `core/src/ocx_exec_backend.rs::PathMapper` —
  `<app_files>/runtime/rootfs/root/workspace` ⇄ `/root/workspace`
  (envs `OCX_DEBIAN_ROOTFS`, `OCX_WORKSPACE_GUEST`); usado em cwd, argv e
  `apply_patch`.
- **Streaming/timeout/cancel**: stdout/stderr lidos por linhas (mesmo
  formato do hoje), exit code e timeout propagados; cancelamento mata o
  proot (`kill` no processo raiz — `--kill-on-exit` propaga à árvore).
- **Sandbox**: o sandbox Linux do Codex (Landlock/seccomp/bwrap) é
  desativado sob `cfg(target_os = "android")`; a fronteira de isolamento
  é o sandbox Android + rootfs (D5 mantido, com o aviso honesto na UI).
- **Aprovações**: `applyPatchApproval`/`execCommandApproval` continuam
  chegando como eventos JSONL → ApprovalSheet existente na UI.

### ADR-007 — Android/NDK

- Alvos: `aarch64-linux-android` (prioridade, release), `x86_64-linux-android`
  (debug/emulador, segunda fase). `armv7` descartado (app já é arm64-only, D1).
- TLS = **rustls** (sem OpenSSL); DNS resolvido pelo sistema (getaddrinfo do
  Android); certificados: `rustls-native-certs`/webpki-roots conforme crate.
- Logging: `tracing` → `android_log-sys` (logcat) sob `cfg(target_os="android")`,
  stderr nos desktops/testes.
- `.so` enxuta: `[profile.release] lto = "thin"`, `codegen-units = 1`,
  `strip = "symbols"`, `panic = unwind` (ADR-004).
- Alinhamento 16 KB: `RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384"` na CI.
- `.so` em `android/app/src/main/jniLibs/<abi>/libcodex_mobile.so` (carregada
  do APK — sem problema W^X; D1/targetSdk 28 inalterados).
- Ciclo de vida: turnos vivem no runtime tokio da `.so` dentro do processo
  do app; o app já usa foreground service para o ambiente — requisito
  mantido para não matar turnos em background.

### ADR-008 — Auth e config no Android

- Fluxo: API key via Settings existente (injetada como env do backend
  `OPENCODEX_PROVIDER_KEY` — nunca em disco/logs, D6 mantido). Login
  ChatGPT (OAuth device-code) continua disponível pelo próprio protocolo
  do app-server (`loginApiKey`/`loginChatGpt`), com o browser do device.
- `CODEX_HOME` do Codex nativo: diretório privado do app
  (`<app_files>/codex-home`), passado por config JSON no `ocx_init`.
- `config.toml`, `AGENTS.md`, MCP servers: geridos pelas telas existentes
  (MCP HTTP; config export) apontando para os paths do app; o workspace do
  agente continua `/root/workspace` no Debian (mesmo FS do mapeamento).

### ADR-009 — CI (build-apk.yml)

- Dispara em push (main + `feat/native-codex-lib`) e `workflow_dispatch`.
- Passos novos: setup Rust (canal do `rust-toolchain.toml` = 1.99.1) +
  targets + cargo-ndk; **`Swatinem/rust-cache`** (o graph demora); build da
  `.so` por ABI (aarch64 release, x86_64 debug opcional); cópia para
  `jniLibs/<abi>/`; `flutter build apk --release` (split + universal);
  fingerprint + artifact inalterados.
- Java 17 + Flutter stable com cache (como hoje).

## Camadas (pós-integração)

```
lib/core/codex/native_transport.dart   ← novo: ProcessTransport via FFI
lib/core/codex/codex_client.dart       ← inalterado (protocolo)
lib/application/session_controller.dart← wiring: escolhe transporte nativo
native/codex_mobile/                   ← crate ponte (cdylib + lib p/ testes)
native/codex/                          ← vendor (patch marcado OPENCODEX)
lib/core/runtime/*                     ← Debian/proot/rootfs inalterado
```
