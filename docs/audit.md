# Auditoria do repositório de origem — OpenCodex

Fonte: `https://github.com/deivid22srk/OpenCodex.git`, branch
`feat/codex-desktop-ui-virtual-env`, commit `79280e4` ("fix(ui): description
de plugin é nullable no CustomizeScreen"). Auditoria executada em 30/11/2026.

## 1. Árvore resumida

```
OpenCodex-source/
├── app/src/main/kotlin/app/opencodex/
│   ├── codex/            → cliente JSON-RPC do app-server (CORE)
│   ├── runtime/          → rootfs/proot/codex: download + exec (CORE)
│   ├── virtualenv/       → sandbox de apps Android (vm_* tools) (CORE Android-nativo)
│   ├── customize/        → skills/plugins/hooks (protocolo experimental) (CORE parcial)
│   ├── github/           → device flow + REST (CORE)
│   ├── data/             → Prefs, SecureStore, modelos (CORE)
│   ├── features/         → paridade: model/list, config/*, steer (CORE)
│   ├── ui/               → telas/tema/componentes Compose (UI — DESCARTADO)
│   └── AppContainer/MainActivity/Application (wiring — DESCARTADO)
├── docs/                 → ARCHITECTURE, CODEX_LIB_ANALYSIS, PARITY, design/, virtualenv/
├── gradle/, scripts/     → build + fetch-proot (INFRA)
└── rootfs/build-rootfs.sh (INFRA — build do rootfs)
```

## 2. Classificação

| Diretório/arquivo | Veredito | Observação |
|---|---|---|
| `ui/**` (screens, theme, components, AppViewModel) | **UI — descartado** | Nenhum arquivo, estilo, layout ou asset foi portado, citado ou usado como base de código. |
| `codex/Protocol.kt`, `CodexClient.kt`, `JsonLineParser.kt`, `TurnStateMachine.kt`, `TurnWatchdogPolicy.kt` | **Core — aproveitado** | Portados para Dart (`lib/core/codex/`) com testes de regressão equivalentes (deltas, dedup, upsert, aprovações, timeout). |
| `runtime/RuntimeConfig.kt` | **Core — aproveitado** | URLs/hashes fixados (rootfs-v1, codex 0.172.0) → `lib/core/runtime/runtime_config.dart`. |
| `runtime/RuntimeManager.kt` | **Core — aproveitado** | Comando proot exato, env determinístico (BUG-001c), parser de linhas com buffer → `runtime_manager.dart`. |
| `runtime/Downloader.kt`, `TarExtractor.kt`, `RootfsInstaller.kt` | **Core — aproveitado** | Download retomável + SHA-256 + extração tar → `downloader.dart`, `rootfs_installer.dart` (package:archive). |
| `virtualenv/**` (Accessibility/MediaProjection/vm_*) | **Core Android-nativo — não portado nesta versão** | Depende de `AccessibilityService`, `MediaProjection` e Manifest Android nativo. Registrado como ❌/🟡 no parity-checklist com justificativa. O conceito "ambiente virtual de execução do agente" (proot + rootfs) **foi** portado (`runtime/`, tela Ambiente). |
| `customize/**` (skills/plugins) | **Core parcial — não portado** | Métodos experimentais (`skills/*`, `plugin/*`) dependem de `experimentalApi`; fora do escopo v1. |
| `github/**` | **Core — aproveitado conceito** | Device flow + REST reimplementado em Dart (`core/config/gh_client.dart`). |
| `data/ProviderConfig.kt`, `SecureStore.kt`, `Prefs.kt` | **Core — aproveitado** | Provedor externo via env `OPENCODEX_PROVIDER_KEY` (chave nunca no config.toml), secure storage → `app_settings.dart`. |
| `features/**` (FeatureProtocol) | **Core — aproveitado** | Métodos validados contra o schema 0.172: `model/list`, `config/batchWrite`, `fuzzyFileSearch`, `turn/steer`, `thread/name|archive|delete|fork`, `thread/compact/start`, `review/start`, `account/rateLimits/read`, `fs/writeFile|readFile`. |
| `docs/**` do original | **Referência** | Informação de protocolo e limitações foi usada como documentação (não como código de UI). |
| `gradle/**`, `rootfs/`, `scripts/` | **Infra — não incluída** | O app novo usa toolchain Flutter/Gradle própria; o rootfs continua distribuído pelos Releases do repo original (assets imutáveis). |

## 3. Linguagem e runtime do core

- **App original**: Kotlin + Jetpack Compose (Android nativo).
- **Core de agente**: binário **Rust oficial** da OpenAI — `codex app-server`
  (`rust-v0.172.0`, musl aarch64), executado dentro de um **rootfs Debian
  trixie arm64** sob **proot** (Termux bundle). Protocolo: JSONL over stdio
  (JSON-RPC sem envelope `jsonrpc`), fixado no schema gerado pelo próprio
  binário (`codex app-server generate-json-schema`).

## 4. Decisão de arquitetura de integração (Seção 6 do briefing)

**Opção 1 escolhida — reaproveitar o core existente via processo local**, com
duas camadas Dart:

1. **Transporte primário (paridade real):** `ProotTransport` (dart:io `Process`)
   spawna exatamente o mesmo pipeline do app original:
   `proot --kill-on-exit --link2symlink -0 -r <rootfs> -b /dev -b /proc -b /sys
   -w /root/workspace /usr/bin/env -i <env> /usr/local/bin/codex app-server
   --listen stdio://`. O `CodexClient` Dart fala JSONL por stdin/stdout. O
   isolamento real é o sandbox do Android + rootfs; a barreira humana é a
   folha de aprovações (decisão D8 do original, mantida).
2. **Transporte secundário (compat):** `OpenAiCompatClient` + `CompatAgentLoop`
   (SSE streaming, tool calls, `apply_patch`) para endpoints OpenAI-compatíveis
   diretos — usado no modo `exec` (tarefa única) e em desktop, onde o rootfs
   arm64 não existe.

Racional: a Opção 2 (portar o agente para Dart) exigiria re-implementar o
agente inteiro e nunca teria paridade real; a Opção 3 (backend remoto) exigiria
um servidor e viola o requisito "100% no APK". A Opção 1 reusa **o mesmo
binário oficial** que acompanha os releases da OpenAI (mesma conclusão do
`CODEX_LIB_ANALYSIS.md` original).
