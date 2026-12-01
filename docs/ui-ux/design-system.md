# Design System — OpenCodex Flutter

Fonte da verdade: `lib/design_system/` (tokens) + `buildOcTheme` (tema Material 3). Regras de uso abaixo; qualquer valor fora destes tokens precisa de justificativa no PR.

## 1. Cores (`oc_palette.dart`)

Três paletas completas — `ocDarkColors` (charcoal quente, padrão), `ocLightColors` (papel quente), `ocAmoledColors` (preto puro) — com acento comutável via `ocWithAccent` (`ocAccentChoices`: Ember/Terracotta/Verdigris/Indigo/Rose/Amber/Moss).

**Acesso:** `context.oc` (ThemeExtension registrada em `buildOcTheme`). Nunca use `Colors.*`/`Color(0xFF…)` em widgets: use um slot semântico. Cores de status: `success/danger/warning/info`. Superfícies: `background → surface → surfaceHigh → surfaceOverlay`. Texto: `textPrimary → textSecondary → textTertiary`.

**Contraste (WCAG 2.1 relativo, verificado na R1 e re-verificado pelo Crítico na R1):** todos os pares texto/superfície usados pela UI passam de AA (≥ 4.5:1). Valores-chave: light textTertiary/bg 5.38 · accent/bg 4.98 · onAccent/accent 5.13; dark textTertiary/surfaceHigh 4.85; AMOLED textTertiary/surfaceHigh 4.80. Ao alterar qualquer cor, reexecutar o cálculo (script no histórico da R1) — tema claro quebrou AA antes da R1.

**Transição de tema:** `OcColors.lerp` interpola todos os 22 slots (R1) — trocas de tema fazem fade, não salto.

## 2. Espaço / Raio / Sombra (`oc_dimens.dart`)

| Token | Valor | Uso |
|---|---|---|
| `OcSpace` | xs 4 · sm 8 · md 12 · lg 16 · xl 24 · xxl 32 · xxxl 48 | Todo padding/margin/gap |
| `OcRadius` | sm 8 · md 12 · lg 16 · xl 20 · composer 24 · sheet 24 · full 999 | Todo `BorderRadius.circular` |
| `OcMotion` | fast 140ms · normal 220ms · slow 380ms · shimmer 1100ms · bubbleFade 800ms · `emphasized/spring` curves | Toda duração/curva de animação |
| `OcShadow` | `soft` · `composer` | Sombras de card/composer |

**A11y de toque:** alvos clicáveis ≥ 40-44dp (send button 48dp, accent picker 44dp, copy 44dp, itens de rail/menu com padding `lg`).

## 3. Tipografia (`oc_typography.dart`)

Inter (UI) + JetBrains Mono (código/diff/terminal) via google_fonts com fallback offline. Escala: `displayLarge 44 → labelSmall 10.5`. Cores derivadas **da paleta** (não há valores duplicados — drift de contraste é impossível por construção). Para código use `OcType.mono(brightness:, size:, color:)`; para chips inline `OcType.monoChip`. Não use `fontFamily: 'monospace'`.

## 4. Tema (`theme.dart`)

`buildOcTheme(OcColors)` — Material 3 completo: AppBar, cards, listas, inputs, botões, chips, dialogs, sheets, menus, snackbars, sliders, tabs, switches, page transitions (Zoom M3). `OcThemeMode` = system/dark/light/amoled. Regras:

- Componentes novos **devem** ser estilizados pelos temas acima; adicionar um tema novo ao `buildOcTheme` em vez de decorar widgets pontualmente.
- Mutação de settings: **sempre** `AppSettings.copy()` → mutar a cópia → reatribuir. `updateShouldNotify` é `identical`; mutar in-place silencia UI e persistência (bug OC-001/002/CR-01).

## 5. Componentes compartilhados (`presentation/widgets/`)

| Componente | Uso |
|---|---|
| `OcPageHeader` | Header padrão de página (título `headlineSmall`, subtítulo opcional, actions à direita). Usado em runtime/files/mcp/features/customize. Home (logo), chat/x11 (AppBar) e settings (hero) são exceções deliberadas. |
| `EmptyState` | Estado vazio (título + corpo + ação opcional) |
| `SkeletonThreadList` | Loading da home (shimmer com `OcMotion.shimmer`) |
| `StatusChip` | Chip de status com dot; altura ≥ 40dp quando clicável |
| `SectionHeader` | Rótulo de seção (`textTertiary`, tracking 1.1) |
| `SettingsTile` | Linha de configuração com ícone/trailing |
| `ThreadTile` | Item de conversa (título + subtítulo, ellipsis) |
| `CodeBlock` / `DiffView` | Código com highlight; diff unificado/side-by-side com scroll horizontal |
| `Composer` | Input flutuante; chips em `Flexible`+`Wrap`; send 48dp com `Semantics` |
| `FeaturePanel` | Sheet de 5 abas (`feature_panel/` com 1 arquivo por aba) |
| `ApprovalSheet` / `ModelPickerSheet` | Aprovações e seleção de modelo — sempre `useSafeArea` + scroll |

**Cards:** contêineres `Material(color: colors.surface, shape: RoundedRectangleBorder(radius: OcRadius.lg, side: BorderSide(colors.border)))` — nunca `Container` decorado com `ListTile` dentro (splash invisível, OC-056).

## 6. Estados de interface (obrigatório por tela)

Toda tela assíncrona define os 4 estados: **loading** (skeleton/spinner), **vazio** (`EmptyState` com ação), **erro** (banner/card com `retry` — nunca engolir `catch`), **dados**. Erros vêm com ação de retry (`ref.invalidate` ou reload local). Referências: `mcp_screen` (AsyncValue ramificado), `files_screen` (banner + retry), `features_screen`, `feature_panel/*` (triade completa por aba).

## 7. Acessibilidade

- `Semantics` em todo controle só-ícone (send/stop, popup menus, accent picker).
- Labels de Semantics e strings de UI via `AppStrings` (pt-BR + en) — nada de texto de leitor de tela hard-coded.
- `SegmentedButton` denso (<420dp) sem ícones; texto do header em `Expanded`+ellipsis.
- SafeArea em telas sem AppBar (wide shell) e `useSafeArea: true` em sheets críticos.

## 8. L10n

`AppStrings` (hand-rolled, sem codegen): getters + `AppStrings.pt/en`; acessar via `context.s`. Strings de controllers usam `AppStrings.of(Locale(...))` (ver `providers.dart` stepOf). Novas strings entram nos dois mapas. Locale `system` resolve do dispositivo com fallback pt-BR.

## 9. Verificação

- Goldens estritos: `flutter test test/goldens/` — 12 capturas (320/411/900dp, textScale 2.0, dark/light, estados) falham com **qualquer** exceção de layout; comparação de pixels com tolerância de AA documentada em `how-to-verify.md`.
- `flutter analyze` → 0 issues; `dart format .` limpo.
- CI: `build-apk.yml` roda analyze + test + APKs em cada push da branch.
