# BACKLOG — OpenCodex Flutter

Lista priorizada de bugs, melhorias e funcionalidades pendentes, comparando com
o Codex CLI real (0.172.0). Ordem de prioridade do loop:
(1) build quebrado, (2) crashes/bugs, (3) paridade CLI, (4) UI/UX,
(5) performance/qualidade.

## P0 — correção imediata
- (vazio) Todos os builds em main verdes no Analyze/Test; o único failure
  (b7253c3) foi rede (download do Kotlin) e foi revalidado no build seguinte.

## P1 — paridade com o Codex CLI
- [ ] **Perfis múltiplos** (`profiles` do config.toml) com troca rápida.
- [ ] **MCP stdio dentro do rootfs** — hoje só HTTP; expor `mcp add/list/remove`
  via CLI dentro do proot para servidores stdio.
- [ ] **Pesquisa na web real** — toggle existe; avaliar ferramenta do provedor.

## P2 — UI/UX e qualidade
- [ ] Acessibilidade (resto): contraste AA no tema claro, alvos de toque ≥ 48dp
  nos chips, `Semantics` nos demais cards.
- [ ] `flutter analyze` sem infos residuais (migração `material_ui`).

## P3 — performance
- [ ] Medir tempo de startup e uso de memória em sessão real (precisa de
  aparelho).
- [ ] Reduzir tamanho do APK (split por ABI já ativo; avaliar tree-shaking de
  fontes).

## Descobertas / ideias novas
- Notificações de aprovação além do fim de turno.
- Diff "aceitar/rejeitar por arquivo" quando o transporte permitir.
- Custos por token quando o provedor reportar.

## Concluído
- [x] Contador de tokens por conversa (Ciclo 1).
- [x] Arquivar/desarquivar conversa (Ciclo 1).
- [x] Anexo de imagem no prompt (Ciclo 2).
- [x] `config/read` sincronizado ao abrir + modelo/aprovação/sandbox no
  `thread/start` (Ciclo 3).
- [x] Import/export de config em TOML, sem segredos (Ciclo 4).
- [x] Compartilhar/exportar conversa em Markdown (Ciclo 5).
- [x] Atalhos de teclado no composer: Ctrl/Cmd+K, Ctrl/Cmd+Enter, Esc (Ciclo 6).
- [x] Rótulos de acessibilidade nos botões + semântica em CommandCard/DiffView (Ciclo 7).
- [x] `/review` com alvo: uncommitted, branch base, commit ou instruções (Ciclo 8).
- [x] Skeleton de carregamento (shimmer) na Home (Ciclo 9).
- [x] Busca full-text no histórico com `thread/search` + snippets (Ciclo 10).
- [x] Workspace/projetos: subpastas do workspace, criar projeto e iniciar
  conversas no `cwd` do projeto (Ciclo 11).
- [x] Painel de features experimentais (`features list` + toggle) (Ciclo 12).
- [x] RepaintBoundary por item na timeline (performance do streaming) (Ciclo 13).