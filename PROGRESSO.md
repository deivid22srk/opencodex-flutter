# PROGRESSO — OpenCodex Flutter

Log de ciclos (data/hora, o que foi feito, resultado do build). Binário de
referência: `codex-cli 0.172.0` (`app-server`, schema gerado com
`app-server generate-json-schema --experimental`).

## Como este arquivo é usado

- Ler este arquivo e o `BACKLOG.md` no início de cada ciclo.
- Registrar cada ciclo com data/hora UTC, arquivos tocados e resultado do CI.
- Se o contexto da conversa reiniciar, o trabalho continua do último ciclo
  registrado aqui.

## Ciclos

### Ciclo 1 — 2026-12-01 (token usage + archive/unarchive)

Objetivo: fechar duas lacunas de paridade documentadas na matriz (`docs/parity-checklist.md`).

**Contador de tokens (era 🟡)**
- `lib/core/codex/wire_types.dart`: novos `TokenUsage`, `TokenBreakdown`,
  `TokenUsageEvent` (parse tolerante de `thread/tokenUsage/updated`).
- `lib/core/codex/codex_client.dart`: trata a notificação
  `thread/tokenUsage/updated` e emite `TokenUsageEvent`.
- `lib/application/session_controller.dart`: `SessionState.tokenUsage`,
  limpo ao trocar de thread; atualizado no evento.
- `lib/presentation/screens/chat_screen.dart`: chip "N tok" no composer e
  linhas de total/contexto no `/status`.
- Teste: `test/token_usage_test.dart` (parse, payload incompleto, janela 0,
  notificação → evento).

**Arquivar/desarquivar (CLI `archive`/`unarchive`)**
- `CodexClient.archive/unarchive/listArchivedThreads`; `threadListParams(archived:)`.
- `SessionController.archiveThread/unarchiveThread/loadArchivedThreads` +
  `SessionState.archivedThreads`.
- Home: ação "Arquivar" no long-press, botão de arquivadas com lista e
  "Desarquivar"; `/archive` no chat e no hint do composer.
- l10n pt/en para os novos textos.

**Validação**
- `dart format` limpo nos arquivos alterados.
- Lógica pura validada com `dart run` (script standalone sobre
  `wire_types.dart`): parse de tokens, `threadListParams(archived:)`,
  timestamps — tudo OK.
- `flutter analyze`/`flutter test` rodam no CI (o Termux arm64 não tem Flutter
  Linux; o host Linux do Flutter só distribui x64). CI é a fonte de verdade.

**Build**: run `46633037838` — Analyze ✅ e Test ✅ (commit 5003e1b).

### Ciclo 2 — 2026-12-01 (anexo de imagem)

**Anexo de imagem (era 🟡)**
- `CodexClient.buildTurnInput` gera itens `text` + `localImage`; caminhos do
  seletor Android são copiados para `/root/workspace/.oc-attachments/` por
  `importImageToWorkspace` (o app-server no proot precisa de caminho guest).
- `startTurn`/`steer` aceitam `imagePaths`; `send`/fila carregam as imagens.
- Chat: botão "+" abre `file_picker`, mostra prévias com remover e envia junto.
- Balão do usuário mostra chips dos anexos.
- Testes: `buildTurnInput` (texto puro, caminho guest, host descartado, misto).
- Bug corrigido: fake de `ProcessTransport` no teste não implementava
  `exitSummary` (quebrava o Analyze do commit anterior).

**Build**: Analyze ✅ / Test ✅ no run do commit 5003e1b.

### Ciclo 3 — 2026-12-01 (config/read)

**Sincronização de config (era implícita)**
- `ConfigSync.fromConfig` (puro/testável) extrai modelo/esforço/aprovação/
  sandbox de `config/read`.
- `SessionController.syncConfigFromServer` aplica os valores nas settings uma
  vez por sessão (chamado em `loadThreads`); nunca bloqueia se não houver login.
- `newThread` agora envia `model`/`approvalPolicy`/`sandbox` ao `thread/start`.
- Testes: `ConfigSync` (mapeia tudo, ignora vazio/não-string, config vazia).

**Build**: run do commit 67ee69c — Analyze ✅ / Test ✅.

### Ciclo 4 — 2026-12-01 (import/export de config)

**Import/export (era 🟡)**
- `lib/core/config/config_export.dart`: `AppSettingsToml.export` gera um
  `config.toml`-shaped (model, effort, approval, sandbox, web_search,
  `[model_providers.*]`) **sem segredos**; `parse` lê de volta (comentários,
  chaves desconhecidas e campos ausentes tolerados); `ConfigImport.applyTo`
  mescla só o que veio.
- Settings → Avançado: exportar (copiar TOML) e importar (.toml via seletor).
- Testes: `test/config_export_test.dart` (round-trip, sem segredos, merge,
  comentários, vazio).

**Build**: run do 283527d falhou no Analyze (`file_picker` 13.x não tem
`withData`/`PlatformFile.bytes`); corrigido no commit 31a1300 (lê o .toml
do `path`). Segundo warning fatal (`section!`) corrigido em 792312e — Analyze ✅ / Test ✅.

### Ciclo 5 — 2026-12-01 (exportar/compartilhar conversa)

**Export de conversa (era 🟡)**
- `lib/core/config/conversation_export.dart`: `exportConversationMarkdown`
  (puro) converte o timeline em Markdown (usuário/agente/raciocínio/comando/
  diff/notice; pula streaming e vazios).
- Chat: botão de compartilhar no AppBar → `SharePlus.instance.share` (share
  sheet do Android).
- Testes: `test/conversation_export_test.dart` (todos os tipos, skip de
  streaming, conversa vazia).

### Ciclo 6 — 2026-12-01 (atalhos de teclado)

**Atalhos (era 🟡)**
- `lib/presentation/widgets/composer_shortcuts.dart`: tabela pura
  `ComposerShortcut` (Ctrl/Cmd+K foca, Ctrl/Cmd+Enter envia, Esc interrompe)
  com `resolve()` testável.
- Composer envolto em `CallbackShortcuts` com `SingleActivator`.
- Testes: `test/composer_shortcuts_test.dart`.

### Ciclo 7 — 2026-12-01 (acessibilidade)

**Rótulos e semântica**
- 5 `IconButton` sem tooltip receberam rótulo (voltar, recarregar, remover
  servidor, abrir menu, fechar) — leitor de tela lê a ação.
- `CommandCard` e `DiffView` agora expõem `Semantics` com descrição
  (comando/status e “diferenças em N arquivos”).
- Alvos de toque ≥48dp e contraste do tema claro ficam no backlog (P2).

### Ciclo 8 — 2026-12-01 (review com alvo configurável)

**`review/start` com alvo (era fixo em uncommittedChanges)**
- `lib/core/codex/review_target.dart`: `ReviewTarget` (uncommittedChanges /
  baseBranch / commit / custom) gera o wire `ReviewTarget` e valida `isComplete`.
- `CodexClient.startReview([target])`; `SessionController.startReview([target])`
  com notice por tipo.
- Chat: botão de review abre seletor (4 opções) + diálogo para branch/SHA/
  instruções.
- Testes: `test/review_target_test.dart`.
- **CI**: run do b7253c3 passou Analyze ✅ e Test ✅; o Build APK falhou por
  **rede** (download de `kotlin-compiler-embeddable-2.4.20.jar` do GitHub),
  não por código. O código está em `main` e foi revalidado no build do Ciclo 9.

### Ciclo 9 — 2026-12-01 (skeleton de carregamento na Home)

**Estado de carregamento (era 🟡)**
- `SkeletonThreadList` (shimmer, `Semantics` "Carregando conversas") em
  `common.dart`.
- Home mostra o skeleton enquanto o `thread/list` inicial carrega (vazio +
  `busy`) em vez de piscar o empty state; `loadThreads` marca `busy` só no
  primeiro carregamento (refresh não apaga a lista).

### Ciclo 10 — 2026-12-01 (busca full-text no histórico)

**Busca server-side (paridade `thread/search`)**
- `CodexClient.searchThreads(term)` → `thread/search`, com `ThreadSearchHit`
  (thread + snippet) e `extractSearchHits` (puros/testáveis).
- Home: busca com debounce de 350 ms consulta o servidor quando o runtime já
  está conectado (nunca inicia o runtime pela busca) e mostra os resultados
  quando o filtro local por título não acha nada; empty state indica "nenhuma
  conversa encontrada" com o termo.
- Testes: `test/thread_search_test.dart`.

### Ciclo 11 — 2026-12-01 (workspace/Projetos)

**Projetos (era 🟡 workspace único)**
- `CodexClient.listDirectories` (`fs/readDirectory`) e `createProjectDir`
  (`fs/createDirectory`) + `projectPath` (puro, bloqueia `..`/traversal).
- `SessionController.workspace`/`selectWorkspace`/`newProject`; `send` e as
  telas usam o workspace ativo ao criar thread (`cwd` do `thread/start`).
- Home: botão "Workspace / projeto" lista subpastas, marca a ativa e cria
  novo projeto (com sanitização do nome).
- Testes: `test/workspace_test.dart` (slug, traversal, vazio, hífens).

### Ciclo 12 — 2026-12-01 (features experimentais)

**Painel de features (paridade `codex features list` / `--enable`/`--disable`)**
- `ExperimentalFeature` + `extractFeatures` (puros/testáveis) em `wire_types`.
- `CodexClient.listFeatures` (`experimentalFeature/list`) e
  `setFeatureEnabled` (`experimentalFeature/enablement/set`).
- `FeaturesController`/`featuresProvider` (lista + toggle otimista).
- Tela `FeaturesScreen` (rota `/features`, item no menu) com switch por
  feature, estágio/descrição e recarregar.
- Testes: `test/features_test.dart`.

### Correções de CI (transversais)
- `ProcessTransport.exitSummary` faltando no fake de teste → implementado.
- `file_picker` 13.x: sem `withData`/`PlatformFile.bytes` → ler do `path`.
- `config_export.dart`: `section!` redundante (warning fatal) → refeito.
- Imports `runtime_config.dart` não usados após migrar para o workspace ativo
  (Ciclo 11) → removidos. **Lição:** o CI trata warning como erro, então ao
  trocar uma constante por um campo, remover o import que ficou sem uso.
- Build `b7253c3` falhou só por rede (download do Kotlin do GitHub); o código
  compila e empacotou no build seguinte (`b871b4d` verde).

### Ciclo 13 — 2026-12-01 (performance da timeline)

**Repaint isolado**
- Cada item da timeline em `RepaintBoundary` com `ValueKey(entry.id)`: o cursor
  animado do streaming não repinta a lista inteira a cada frame; itens fora da
  tela já não são construídos (`ListView.builder`).

## Limitações conhecidas (honestas)

- Sem Flutter SDK local (arm64 Termux): validação de compilação 100% via CI.
- Custo monetário por token não é exposto pelo app-server 0.172.