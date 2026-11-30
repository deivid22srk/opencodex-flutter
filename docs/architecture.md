# Arquitetura — OpenCodex Flutter

## 1. Visão geral

```
┌───────────────────────── Flutter UI (Material 3) ─────────────────────────┐
│ presentation/: AppShell adaptativo (drawer · 2 painéis · 3 painéis)       │
│ telas: Home · Chat · Diff/Terminal/Arquivos · Ambiente · MCP · Settings   │
└──────────────────────────────────┬────────────────────────────────────────┘
                                   │ Riverpod (controllers)
┌──────────────────────────────────▼────────────────────────────────────────┐
│ application/: SessionController · RuntimeController · Mcp · Venv · Settings│
└──────────────┬────────────────────────────────────────┬───────────────────┘
               │ transporte primário                    │ transporte secundário
┌──────────────▼───────────────────┐   ┌────────────────▼──────────────────┐
│ core/codex/: CodexClient (JSONL) │   │ core/openai_compat/: SSE + loop   │
│ core/codex/: TurnStateMachine    │   │ de agente com tools no host       │
│ core/runtime/: proot + rootfs    │   │ (shell/read/write/apply_patch)    │
└──────────────┬───────────────────┘   └───────────────────────────────────┘
               │ dart:io Process
   proot ── rootfs Debian arm64 ── /usr/local/bin/codex app-server --listen stdio://
```

## 2. Decisões registradas

| # | Decisão | Motivo |
|---|---|---|
| D1 | `targetSdk 28`, `minSdk 26`, ABI única `arm64-v8a` | Android ≥ 29 bloqueia `execve` em diretórios graváveis do app (W^X). Igual ao app original (documentado lá como D1). |
| D2 | Binário oficial do Codex baixado em runtime (nunca no APK) | Acompanha os releases oficiais da OpenAI; APK pequeno; hashes fixados (`RuntimeConfig`). |
| D3 | proot baixado do Release `rootfs-v1` do repo original | Mesmos assets imutáveis + SHA-256 sidecar; sem GPL binária embutida. |
| D4 | Protocolo fixado em `rust-v0.172.0` | `thread/items/list` não existe (`-32601`); histórico via `thread/turns/list` com `itemsView=full`. Toda chamada passa por `CodexClient.call`. |
| D5 | `danger-full-access` + `on-request` por padrão | Sandbox do Codex (Landlock/seccomp) não funciona sob proot; isolamento real = sandbox Android + rootfs; barreira humana = ApprovalSheet. Aviso explícito na UI. |
| D6 | Chaves só em ambiente do processo filho (`OPENCODEX_PROVIDER_KEY`, `GITHUB_TOKEN`) | Nada de segredo em config.toml, disco, logs ou commits. |
| D7 | `TurnStateMachine` e `JsonLineParser` puros, portados 1:1 | Regras de delta/dedup/upsert unit-testadas sem Android (mesma fronteira do original). |
| D8 | Transporte OpenAI-compat como *fallback* e para `exec` | Permite desktop e provedores customizados; nunca substitui a paridade do app-server no Android arm64. |
| D9 | MCP apenas HTTP (streamable) | stdio exigiria runtime local (node/python) para o servidor MCP; via runtime Codex, MCP segue configurável em `config.toml`. |
| D10 | i18n própria (`AppStrings`) + flutter_localizations | Zero codegen, compile-time safe, pt-BR/en. |

## 3. Camadas

- `design_system/` — tokens (cores, tipografia Inter/JetBrains Mono, raios,
  sombras, motion), tema Material 3 com 4 modos (dark/light/AMOLED/system) e
  acento configurável via `OcColors` (ThemeExtension).
- `core/codex/` — wire types tolerantes, parser JSONL, máquina de estados de
  turno e cliente RPC (portas fiéis de `Protocol.kt`/`JsonLineParser.kt`/
  `TurnStateMachine.kt`/`CodexClient.kt`).
- `core/runtime/` — downloader retomável com SHA-256, instalador do rootfs
  (6 passos), transporte proot (comando + env determinísticos).
- `core/openai_compat/` — parser SSE, cliente de chat completions com
  assembly de tool calls, registro de tools de host (shell/read/write/
  apply_patch com escopo de workspace), loop de agente com cancelamento.
- `core/config/` — settings (equivalente do `config.toml` que a UI expõe),
  provedores OpenAI-compat, MCP client/store, ambientes de execução (venv),
  GitHub device flow.
- `application/` — controllers Riverpod (DI manual, como o `AppContainer`).
- `presentation/` — shell adaptativo, telas e componentes reutilizáveis.

## 4. Layout adaptativo

- **Compacto (< 640 dp)**: drawer + AppBar; chat em tela cheia com composer
  flutuante; Diff/Terminal/Arquivos em bottom sheets (chips acima do composer).
- **Médio (≥ 640 dp)**: rail lateral de navegação (Home/Ambiente/Arquivos/
  MCP/Configurações).
- **Expandido (≥ 1100 dp)**: 3 painéis — rail + timeline + painel contextual
  fixo (abas Diff/Terminal/Arquivos).

## 5. Segurança

- `targetSdk 28` (W^X) — decisão documentada, lint de SDK antigo desligado.
- Chaves em `flutter_secure_storage` (Keystore no Android) e injetadas apenas
  no ambiente do processo filho.
- Nenhum segredo em logs (logger recebe apenas mensagens de protocolo).
- Extração tar com `allowAbsoluteSymlinks: false`.
- Rootfs/Codex/proot verificados por SHA-256 fixado ou sidecar; arquivo
  corrompido é apagado automaticamente.

## 6. Limitações conhecidas (v0.1.0)

- Sem foreground service: turnos muito longos com o app em segundo plano
  podem ser interrompidos pelo sistema (paridade parcial com o
  `RuntimeService` do original).
- Sandbox de apps Android (vm_*) da branch original não portado — ver
  parity-checklist.
- `plugin/*`/`skills/*` (experimentalApi) não expostos na UI.
- O parser de protocolo segue 0.172; atualizar o Codex exige revisar os wire
  types (`codex app-server generate-json-schema`).
