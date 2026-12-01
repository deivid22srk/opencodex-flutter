# Codex vendorizado — procedência

- **Upstream**: https://github.com/openai/codex
- **Tag fixada**: `rust-v0.172.0`
- **Commit**: `3d86e43b075adeba2193ec5c22ac92f55afd82e6` (2026-11-23)
- **Licença**: Apache-2.0 — `LICENSE` e `NOTICE` preservados na raiz deste
  diretório e reproduzidos junto ao fork. Toda modificação nossa é marcada
  com `// OPENCODEX:` no código e/ou commits com prefixo `[codex-patch]`.

## O que foi vendorizado

Snapshot **sem histórico git** (não é submódulo — decisão ADR-003), contendo:

- `codex-rs/` — workspace Cargo completo e intacto (todos os members, para
  não quebrar a resolução do workspace);
- `LICENSE`, `NOTICE`, `SECURITY.md`, `README.md`, `CHANGELOG.md`;
- `docs/` e `patches/` do upstream.

**Removido** (não usado, para manter o repositório navegável): `codex-cli/`
(Node), `sdk/`, `third_party/`, `tools/`, `bazel/`, `scripts/`,
arquivos Bazel/Nix (`BUILD.bazel`, `MODULE.bazel*`, `defs.bzl`, `rbe.bzl`,
`flake.*`, `justfile`), `package.json`/`pnpm*`. Nenhum member do workspace
Cargo de `codex-rs` foi removido.

## Por que `rust-v0.172.0`

O app já valida paridade de protocolo contra o binário oficial
`codex-aarch64-unknown-linux-musl 0.172.0` (`docs/architecture.md`, D4;
`runtime_config.dart`, `codexVersion = '0.172.0'`). Vendorizar a mesma
versão garante que os wire types em Dart (`lib/core/codex/wire_types.dart`)
continuam corretos e que `thread/turns/list` etc. se comportam como
validado.

## Como atualizar o Codex do upstream mantendo nossos patches

1. Identifique nossos patches:
   ```bash
   rg -l "OPENCODEX:" native/codex/codex-rs
   git log --oneline --grep='\[codex-patch\]'
   ```
   patches esperados (fonte da verdade: `docs/ARCHITECTURE.md`):
   - `app-server-transport/src/transport/in_memory.rs` + variantes em
     `AppServerTransport` e despacho em `app-server/src/lib.rs`
     (transporte in-process);
   - `core/src/ocx_exec_backend.rs` + hook no spawn de shell
     (`ExecBackend` → proot Debian no Android);
   - feature-gates Android (`cfg(target_os = "android")`) no sandbox Linux,
     TUI/keyring fora do caminho do app-server.
2. No clone upstream: `git fetch --depth 1 origin tag <novo-tag>` e gerar
   um patch diff do snapshot antigo → novo **aplicando nossos patches**:
   ```bash
   git -C native/codex format-patch? # não — snapshot novo:
   # a) clonar upstream no novo tag para /tmp/codex-new
   # b) rsync -a --delete (mesmos excludes de CODEX_UPSTREAM.md)
   #    para native/codex/, preservando arquivos nossos:
   #    cp /tmp/codex-new/... (árvore limpa)
   #    git checkout native/codex/codex-rs/app-server-transport/src/transport/in_memory.rs
   #    (e demais arquivos OPENCODEX)
   # c) resolver conflitos nos arquivos upstream que tocamos
   #    (transport/mod.rs, transport.rs, lib.rs, spawn de shell)
   ```
3. Reaplique e ajuste os patches (os `cfg`/marcadores `// OPENCODEX:`
   funcionam como mapa de conflito).
4. `cargo check -p codex-mobile` + `cargo test` + build CI; atualize o tag
   e o commit acima; atualize `docs/ARCHITECTURE.md` (ADR-001) e o
   `codexVersion`/hashes em `runtime_config.dart` **só depois** de validar.
5. Commit: `[codex-patch] bump vendored codex to <tag>`.

## Alternativa considerada e descartada

Submódulo de um fork na conta do dono: mantém o histórico upstream e evita
123 MB no repositório, mas adiciona um passo de init de submódulo à CI
(fácil de errar em forks/PRs) e dificulta commits diretos nossos sobre a
árvore vendorizada. Snapshot sem histórico é a opção preferida do prompt e
a mais simples de rebasar (passo 2 acima).
