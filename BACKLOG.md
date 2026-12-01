# BACKLOG — OpenCodex Flutter

Lista priorizada de bugs, melhorias e funcionalidades pendentes, comparando com
o Codex CLI real (0.172.0). Ordem de prioridade do loop:
(1) build quebrado, (2) crashes/bugs, (3) paridade CLI, (4) UI/UX,
(5) performance/qualidade.

## P0 — correção imediata
- (vazio) Observar o resultado do CI do Ciclo 1; se falhar, corrigir antes de
  qualquer item novo.

## P1 — paridade com o Codex CLI
- [ ] **Anexo de imagem no prompt** — o `turn/start` aceita `input` multimodal
  (`type: "image"`), mas o seletor de imagens não está plugado no composer
  (`onAttachImage` existe e não é ligado). Implementar file picker + envio.
- [ ] **`config/read` aplicado ao abrir o app** — hoje a UI usa defaults locais;
  ler `config/read` no início e sincronizar modelo/esforço/aprovação/sandbox.
- [ ] **Import/export de config** — exportar/importar o JSON de settings
  (SharedPreferences) por arquivo, além de edição direta do TOML.
- [ ] **Perfis múltiplos** (`profiles` do config.toml) com troca rápida.
- [ ] **MCP stdio dentro do rootfs** — hoje só HTTP; expor `mcp add/list/remove`
  via CLI dentro do proot para servidores stdio.
- [ ] **Pesquisa na web real** — toggle existe; avaliar ferramenta do provedor.
- [ ] **`resume` com picker remoto / busca em todo o histórico**
  (`thread/search`) além do filtro local por título/preview.
- [ ] **`codex review` com alvo configurável** (hoje fixo em
  `uncommittedChanges`; CLI aceita base branch/commit).

## P2 — UI/UX e qualidade
- [ ] Acessibilidade: rótulos semânticos nos cards de comando/diff, contraste
  AA no tema claro, alvos de toque ≥ 48dp nos chips.
- [ ] Atalhos de teclado (tablet/desktop): Ctrl/Cmd+K, Ctrl+Enter, Esc.
- [ ] Exportar/compartilhar conversa (share_plus) — estrutura pronta, falta botão.
- [ ] Estados de carregamento com skeleton na Home e no painel de recursos.
- [ ] `flutter analyze` sem infos residuais (migração `material_ui`).

## P3 — performance
- [ ] Virtualização já existe (`ListView.builder`); medir rebuilds do timeline
  com turnos longos e memoizar `MessageBubble`.
- [ ] Reduzir tamanho do APK (split por ABI já ativo; avaliar tree-shaking de
  fontes).

## Descobertas / ideias novas
- Notificações de aprovação além do fim de turno.
- Diff "aceitar/rejeitar por arquivo" quando o transporte permitir.
- Custos por token quando o provedor reportar.

## Concluído
- [x] Contador de tokens por conversa (Ciclo 1).
- [x] Arquivar/desarquivar conversa (Ciclo 1).