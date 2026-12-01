# Rodada 01

## Criador

**Problemas corrigidos (IDs):** OC-001, OC-002, OC-003, OC-004, OC-005, OC-006, OC-007, OC-008, OC-009, OC-010, OC-011, OC-012, OC-013, OC-014, OC-015, OC-016, OC-022 (parcial), OC-023, OC-024, OC-027, OC-034, OC-055, OC-056 — todos os Críticos da auditoria mais os Altos de maior impacto.

**Resumo das mudanças por ID:**

- **OC-001/OC-002 (Crítico funcional)** — `AppSettings.copy()` novo em `app_settings.dart` (copia inclusive os valores seguros que ficam fora do `toJson`). `settings_screen._update` e `chat_screen.apply/applyPolicy` agora clonam antes de mutar → tema/acento/idioma aplicam na hora e a persistência via `ref.listen` de `app.dart` voltou a disparar. `setState` desnecessário removido do `_update`.
- **OC-003 (Crítico, overflow)** — header da Home reescrito com `LayoutBuilder`: em <460dp os ícones secundários (painel de features/arquivadas) entram em `PopupMenuButton` e o botão "Nova conversa" vira ícone-only; título com `Expanded` + ellipsis. Verificado estritamente a 320dp, 411dp e textScale 2.0 (goldens sem exceção).
- **OC-004 (Crítico, acessibilidade)** — paleta recalculada com WCAG relativo (script, não olho-métrico): light `textTertiary #9B948A→#6B635A` (2.74→5.38:1 no bg), `accent #C05B36→#AD4C2C` (4.0→4.98:1; botão onAccent 4.12→5.13:1), `success/warning` escurecidos; dark `textTertiary #8A8078→#978D84` (≥4.5 em surfaceHigh/overlay); AMOLED `textTertiary→#8A8078`. `OcType.textTheme` agora deriva as cores da paleta (sem duplicação que permita drift).
- **OC-005** — AppBar do chat: 6 IconButtons → 3 + `PopupMenuButton` (paleta de comandos, fork, revisão).
- **OC-006** — `_StatusCard` do runtime: botões movidos para `Wrap` próprio (overflow ocorria exatamente no estado de erro).
- **OC-007** — composer: chips em `Flexible`+`Wrap`; `_ModelChip` com `maxWidth 180` + ellipsis; chip de tokens idem.
- **OC-008/009/010** — confirmação `AlertDialog` para excluir conversa, remover servidor MCP e desinstalar plugin (botão destrutivo com `danger`/`onAccent`).
- **OC-011** — MCP: `AsyncValue` ramificado (loading com spinner, erro com retry via `ref.invalidate`, vazio, dados) — nada mais mostra "Nenhum servidor configurado" durante loading/erro.
- **OC-012** — Files: `_error` com banner + retry; "Workspace vazio" só quando realmente vazio.
- **OC-013** — `model_picker._load`: `if (!mounted) return;` nos 2 `setState` pós-await; erro com `s.retry`.
- **OC-014** — approval sheet com `useSafeArea: true` + `SafeArea(top:false)` interno.
- **OC-015** — `SafeArea(bottom:false)` em home/runtime/files/mcp (wide shell sem AppBar renderizava sob a status bar).
- **OC-016** — seletor de acento: 44dp, `InkWell` circular, `Semantics(label, selected, button)` + `Tooltip`.
- **OC-022 (parcial)** — diálogo de status do chat com `SingleChildScrollView`.
- **OC-023** — `SegmentedButton` de tema: `LayoutBuilder` com modo denso (<420dp = sem ícones) — rótulos "Escuro/Claro/AMOLED/Sistema" íntegros a 411dp e 320dp.
- **OC-024** — `_PackageRow`: versão com `Expanded` + ellipsis alinhado à direita.
- **OC-027** — `Colors.green/amber/red` → `colors.success/warning/danger` (customize, onboarding, feature panel).
- **OC-034** — `OcColors.lerp` real campo a campo (transição de tema suave em vez de salto em t=0.5).
- **OC-055** — `flutter analyze` de 83 infos → **0 issues**: imports `flutter/material.dart`→`package:material_ui/material_ui.dart` (36 arquivos), `RadioListTile.groupValue/onChanged`→`RadioGroup` (feature_panel ×2, model_picker ×2), `cupertino_ui` adicionado para `GlobalCupertinoLocalizations` não-deprecado, curly braces, null-aware elements (`?icon`, `'key': ?value`), string escapes/interpolations, `use_build_context_synchronously` (feature_panel `_open` com guard `mounted` do State + constante `Routes.chatThread`), `annotate_overrides` no teste, riverpod declarado em dev_dependencies.
- **OC-056** — `_Section` do settings: `Container`→`Material` com shape + `Clip.antiAlias` (ink splashes dos ListTiles visíveis; assertion "ink splashes may be invisible" eliminada).

**Arquivos alterados (principal):** `lib/core/config/app_settings.dart`, `lib/design_system/oc_palette.dart`, `lib/design_system/oc_typography.dart`, `lib/design_system/oc_dimens.dart`, `lib/app.dart`, `lib/main.dart`, `lib/router.dart` (rotas extraídas para o harness), `lib/presentation/screens/{home,chat,settings,runtime,files,mcp,customize,onboarding}_screen.dart`, `lib/presentation/widgets/{composer,model_picker,approval_sheet,common,app_logo,feature_panel}.dart`, `lib/application/{providers,session_controller}.dart`, `lib/core/**` (lints), `pubspec.yaml` (+cupertino_ui, +riverpod dev), `.github/workflows/build-apk.yml` (trigger da branch), 36 arquivos com import material_ui, testes novos.

**Novos testes/verificação:**
- `test/goldens/ui_screenshots_test.dart` — 10 capturas (320/411/900dp, textScale 2.0, dark/light, estados loading/erro/vazio/dados) com **modo estrito**: qualquer `RenderFlex` overflow falha o teste. Interceptou e comprovou OC-003 (276/652px), OC-023 e OC-056 no estado ANTES.
- Fakes de session/runtime/account/mcp reutilizando os controllers reais (subclasses com `build()` determinístico).
- Fontes Inter/JetBrains Mono/MaterialIcons carregadas via `FontLoader` sob os nomes `Inter_regular`…`JetBrainsMono_500` que o google_fonts efetivamente resolve.

**Como foi verificado:**
- `flutter analyze` → **No issues found!** (baseline: 83 infos)
- `flutter test` → **139 passando** (129 originais + 10 goldens estritos), 00:16
- `dart format .` → 84 files, 0 pendentes
- Capturas depois em `docs/ui-ux/screens/after-*.png` (10)

**Pendências conhecidas (para R2):** OC-017 (split do feature_panel), OC-018/OC-019 (l10n completo + locale do sistema), OC-020/021 (painel de contexto observado/Consumer), OC-022 restante, OC-025→OK já, OC-026/028/029/030/031/032/033/035/036/037/038/039/041/042/044/045/050/051/052 e demais Baixos.

## Crítico

*(preenchido pelo subagente CRÍTICO após o push e o build verde)*
