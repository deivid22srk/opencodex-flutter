# Rodada 02

## Criador

**Problemas corrigidos (IDs):** todos os CRs da crítica R1 + OC-017, OC-019, OC-020, OC-021 (verificado: já estava correto — os `ref.read` restantes são legítimos no diálogo/adapter), OC-022 (completo), OC-025 (status corrigido), OC-026, OC-028 (parcial), OC-030, OC-033 (parcial), OC-035, OC-037, OC-038, OC-039, OC-042, OC-044, OC-045, OC-050, OC-052, OC-053, OC-054 (spinner; chevron p/ R3).

**Crítica R1 tratada:**
- **CR-01 (Crítico)** — `SessionController.syncConfigFromServer` clona via `AppSettings.copy()` antes de mutar (`session_controller.dart`).
- **CR-02** — `await_only_futures` corrigido em `test/flutter_test_config.dart` → **analyze volta a 0 issues** (verificado rodando analyze neste commit).
- **CR-03** — capturas `composer-320` (chips com ellipsis a 320dp) e `feature-panel-411` (sheet offline) adicionadas ao harness → 12 capturas.
- **CR-04** — flags `allowOverflow` removidas do harness; doc comment atualizado. Todas as 12 capturas rodam em modo **estrito**.
- **CR-05** — OC-025 marcado CORRIGIDO (R1) no audit.
- **CR-06** — comentário stale de `app.dart:46-48` atualizado ("all call sites clone first").
- **CR-07** — `PopupMenuItem` usa `Row(icon+text)` com `height: 48` (sem ListTile duplo) em home e chat.
- **CR-08** — margem de tolerância do comparador documentada em `how-to-verify.md`.
- **CR-09** — 3 PNGs `before-*` renomeados para o esquema canônico.

**Trabalho principal da rodada:**
- **OC-017** — `feature_panel.dart` (1060 linhas) dividido em biblioteca + 5 `part` files (`feature_panel/models_tab.dart`, `security_tab.dart`, `threads_tab.dart`, `files_tab.dart`, `status_tab.dart`) — mudança mecânica, zero alteração de API, analyze limpo.
- **OC-019** — locale `system` agora resolve do dispositivo via `localeListResolutionCallback` (fallback pt-BR); ternário morto removido.
- **OC-020** — `_ContextPanel` virou `ConsumerStatefulWidget` com `ref.watch(sessionProvider)` — painel live durante streaming (era snapshot congelado).
- **OC-022** — providers dialog e approvals+sandbox sheet com `SingleChildScrollView` (+ `SafeArea` no sheet).
- **OC-026** — 4 pontos `fontFamily: 'monospace'` → `OcType.mono` (JetBrains Mono real).
- **OC-028 (parcial)** — copy button 44dp; StatusChip ≥40dp quando clicável.
- **OC-030** — Semantics de `common`/`message_bubble`/`diff_view` via `AppStrings` (novas chaves pt/en).
- **OC-033 (parcial)** — diff unificado e side-by-side com `SingleChildScrollView` horizontal + texto de largura natural (alinhamento +/− preservado); virtualização total fica para R3.
- **OC-035** — `OcMotion.shimmer`/`bubbleFade` em uso; `logger` em uso em `main()`; dependência morta **flutter_animate removida** do pubspec.
- **OC-037** — shell: `_Dest(labelKey, icon, path)` única; labels via l10n; rótulo do rail em `Expanded`+ellipsis.
- **OC-038** — fundo do framebuffer X11 vem de `context.oc.codeBackground` (era `0xFF070605` fixo).
- **OC-039** — files sem AppBar aninhada; header leve via `OcPageHeader`.
- **OC-042** — `main()` com `FlutterError.onError` + `runZonedGuarded` logando via `Logger`.
- **OC-044** — item do rail com padding `lg` (alvo ≥44dp) e ícone 20.
- **OC-045** — `pageTransitionsTheme` (Zoom M3 em todas as plataformas).
- **OC-050** — `AppStrings.stepOf(cur,total)` interpolando `%d`; controller de instalação usa l10n.
- **OC-051 (parcial)** — `StatusChip` usa `Theme.of(context)` (não reconstrói TextTheme por build).
- **OC-052** — `OcPageHeader` novo + migrado em runtime/files/mcp/features/customize.
- **OC-053** — chip de imagem anexada com `maxWidth` + ellipsis.
- **OC-054** — status "rodando" com pulso animado (`OcMotion.slow`) no lugar do `•••` estático.

**Arquivos alterados:** `lib/main.dart`, `lib/app.dart`, `lib/application/{providers,session_controller}.dart`, `lib/design_system/{theme,oc_dimens}.dart`, `lib/presentation/shell/app_shell.dart`, `lib/presentation/screens/{chat,settings,runtime,files,mcp,features,customize,onboarding,x11}_screen.dart`, `lib/presentation/widgets/{common,diff_view,code_block,message_bubble,model_picker,x11_frame_view,oc_page_header.dart (novo)}`, `lib/presentation/widgets/feature_panel/` (5 parts novos), `lib/l10n/app_strings.dart`, `pubspec.yaml` (−flutter_animate), `test/goldens/*`, `test/flutter_test_config.dart`, `docs/ui-ux/*`.

**Como foi verificado:** `flutter analyze` → **No issues found** · `flutter test` → **141 passando** (139 + composer-320 + feature-panel-411) · `dart format .` limpo · 12 capturas estritas regeneradas (`docs/ui-ux/screens/after-*.png`).

**Pendências conhecidas (R3):** OC-031/032 (feedback de catches/erros crus), OC-036 (split do build do chat), OC-040 (validação onboarding/contador composer/fallback URL), OC-043 (varredura fina de literais), OC-051 (setState granular do composer), OC-054 (chevron), virtualização total do diff, OC-046/047/048 (Baixos).

## Crítico

*(a preencher pelo subagente CRÍTICO após o CI)*
