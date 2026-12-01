# OpenCodex Flutter

Cliente **Flutter** para o agente [Codex](https://github.com/openai/codex) da
OpenAI no Android — interface 100% nova inspirada no **Codex Desktop** (layout
em painéis, timeline do agente, cards de comando/diff, composer flutuante)
combinada com o clima do **Claude Code Desktop** (carvão quente, acento
terracota "ember", tipografia Inter + JetBrains Mono, respiro e foco).

O app roda o **binário oficial do Codex (`app-server`, rust-v0.172.0)** dentro
de um rootfs Debian arm64 sob proot — a mesma arquitetura validada pelo app
OpenCodex original (Kotlin), agora com UI em Flutter. Sem terminal visível:
apenas chat, cards de comando, diffs e aprovações.

> Projeto derivado de [deivid22srk/OpenCodex](https://github.com/deivid22srk/OpenCodex)
> (branch `feat/codex-desktop-ui-virtual-env`), MIT. A UI antiga **não** foi
> portada — todo o visual e os componentes são novos (ver `docs/audit.md`).

## Funcionalidades

- Conversas reais do Codex (threads, histórico, resume, fork, renomear, apagar)
- Streaming de mensagens, raciocínio recolhível, cards de comando e diffs
- Aprovações com pré-visualização (uma vez / sessão / negar) e modos
  `on-request` / `never` + sandbox (com avisos honestos sob proot)
- Slash commands (`/new /model /approvals /diff /review /init /compact /status
  /fork /mcp /env /theme /help /quit`) e menção `@` de arquivos (`fuzzyFileSearch`)
- Painéis Diff (unificado/lado a lado), Terminal e Arquivos (visualizador com
  highlight)
- Ambiente virtual: instalador do rootfs/proot/Codex em 6 passos, status
  ligado/desligado, pacotes e logs
- Servidores MCP (HTTP), ambientes de execução (venv-like), GitHub (device flow)
- **Ambiente gráfico X11**: Xvfb + VNC no rootfs e um botão no chat abre uma
  tela com a imagem ao vivo e toque/teclado — a IA pode testar apps gráficos
  com `DISPLAY=:99` ([guia](docs/x11.md))
- **Aceleração 3D real (Turnip + Zink)**: mesmo caminho que o Termux usa —
  Zink (OpenGL) → Turnip (Vulkan) → Adreno via `/dev/kgsl-3d0`, com
  diagnóstico honesto na tela X11 ([guia](docs/gpu-3d.md))
- Temas Escuro/Claro/AMOLED/Sistema com acento configurável, pt-BR e English
- Transporte secundário OpenAI-compatível para `exec` (tarefa única) e desktop

## Como funciona (Android arm64)

1. Na primeira execução, o app baixa o ambiente (~70 MB rootfs + ~120 MB Codex)
   dos Releases — download retomável com SHA-256 verificado.
2. `proot` sobe o rootfs Debian e executa `codex app-server --listen stdio://`.
3. O app fala JSONL por stdin/stdout (mesmo protocolo do app original).
4. Chaves ficam no `flutter_secure_storage` e são injetadas só no ambiente do
   processo filho (`OPENCODEX_PROVIDER_KEY`, `GITHUB_TOKEN`) — nunca em disco.

`minSdk 26`, `targetSdk 28` (decisão D1 do projeto original: Android ≥ 29
bloqueia `execve` em diretórios do app), ABI `arm64-v8a`.

## Correções de protocolo (paridade com a referência)

- **`config/read` / `model/list`**: o app-server 0.172 rejeita requisições sem
  o membro `params` (`[-32600] Invalid request: missing field 'params'`), mesmo
  quando o payload é vazio. `CodexClient.call()` agora sempre envia `params`
  (default `{}`) — validado contra o binário oficial
  `codex-aarch64-unknown-linux-musl` 0.172.0.
- **Mensagem duplicada**: o app-server faz eco do `userMessage` com um ID
  estável do servidor; a mensagem otimista (`u-*`) agora é reconciliada pelo
  corpo normalizado na mesma thread (FIFO), em vez de virar uma segunda bolha.
  Espelha `reconcileUpsert` de `AppViewModel.kt` no branch
  `feat/codex-desktop-ui-virtual-env` (BUG-002 do relatório da referência).
- **Onboarding ao reiniciar**: toda mutação de `settingsProvider` agora é
  persistida automaticamente (`SettingsStore.save`), então `onboarded = true`
  sobrevive ao fechamento do app.
- **"21/1" nas conversas recentes**: `createdAt`/`updatedAt` do app-server vêm
  em segundos Unix; a conversão para ms foi corrigida (antes o app renderizava
  21/01/1970 para conversas criadas hoje).

## Build

### Integração nativa (caminho principal — branch `feat/native-codex-lib`)

O Codex agora roda **embutido in-process** como `libcodex_mobile.so`
(app-server vendorizado em `native/codex/`, crate ponte em
`native/codex_mobile/`). Ver [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)
(ADRs) e [`docs/AUDITORIA.md`](docs/AUDITORIA.md).

Pré-requisitos: Flutter SDK + Android SDK/NDK (r27+) e Rust via `rustup`
(a toolchain 1.99.1 é fixada em `native/codex_mobile/rust-toolchain.toml`).

```bash
# 1. Dart
flutter pub get
flutter analyze
flutter test

# 2. Biblioteca nativa (por ABI; precisa do NDK no ANDROID_HOME/ndk/*)
rustup target add --toolchain 1.99.1 aarch64-linux-android x86_64-linux-android
cargo install cargo-ndk
cd native/codex_mobile
export RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384"   # Android 15+
cargo ndk --platform 26 -t arm64-v8a -t x86_64 \
  -o ../../android/app/src/main/jniLibs build --release --lib

# 3. Rust unidade (host, sem NDK)
cargo test --lib

# 4. APK
flutter build apk --release --split-per-abi
```

A `.so` entra em `android/app/src/main/jniLibs/<abi>/` e é empacotada no APK
pelo Gradle automaticamente (não commite o binário). O transporte proot
(binário externo + pipes) permanece só como fallback para binários sem a
`.so` — remoção planejada na fase 6.

### Ambiente local sem Android SDK

`cargo check`/`cargo test` da crate ponte funcionam em host Linux puro
(`cd native/codex_mobile && cargo test --lib`). O build do APK sempre roda
no CI.

### CI

O CI (`.github/workflows/build-apk.yml`) roda analyze + testes Dart,
`cargo fmt --check` + `clippy` + `cargo test` Rust, compila a `.so` por ABI
(alinhamento 16 KB via RUSTFLAGS), empacota e assina os APKs, publica
artefatos em todo push em `main` e `feat/**` (e `workflow_dispatch`), Release
em tags `v*`. Cache Rust via `Swatinem/rust-cache`.

### Assinatura fixa (v0.1.2)

Todo APK — release **ou** debug, local **ou** CI — é assinado com o mesmo
keystore versionado (`android/app/opencodex-release.jks`), então qualquer
atualização instala por cima da anterior sem desinstalar:

- Alias: `opencodex` · senhas: `opencodex-fixed-key` (documentado de propósito)
- SHA-256 do certificado:
  `E5:51:91:B5:35:AD:BA:8A:8A:52:B5:3C:92:70:D8:E0:3C:E2:BE:BE:AB:EE:29:48:38:78:DB:4A:CF:6D:A8:A5`
- O CI imprime o fingerprint a cada build (`apksigner verify --print-certs`);
  se ele mudar, algo de errado aconteceu.
- Para migrar para uma chave privada, crie `android/key.properties`
  (gitignored) apontando para o seu keystore — ele tem precedência — ou use os
  Secrets `KEYSTORE_BASE64`/`KEYSTORE_PASSWORD`/`KEY_ALIAS`/`KEY_PASSWORD`.
  Detalhes em [`docs/signing.md`](docs/signing.md).

## Instalação

1. Baixe o APK (universal ou `arm64-v8a`) da última Release/artefato do CI.
2. Instale (permita apps de origem desconhecida).
3. Abra o app → onboarding → **Preparar ambiente** (use Wi-Fi).
4. Em Configurações → Provedor externo, informe sua chave de API (ou faça login
   ChatGPT pelo fluxo device-code na v0.2); o agente já pode ser usado.

## Documentação

- [`docs/architecture.md`](docs/architecture.md) — decisões e camadas
- [`docs/audit.md`](docs/audit.md) — auditoria do repo de origem (UI descartada)
- [`docs/parity-checklist.md`](docs/parity-checklist.md) — matriz ✅/🟡/❌ vs Codex CLI
- [`docs/design-references.md`](docs/design-references.md) — inventário visual e tokens

## Licença

MIT (ver `LICENSE`). O binário do Codex (Apache-2.0) e o proot (GPL-2.0+) são
baixados em runtime e **não** são distribuídos dentro deste repositório/APK.
