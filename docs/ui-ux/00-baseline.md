# Baseline — Auditoria UI/UX (antes de qualquer alteração)

Data: 2026-12-01 · Branch base: `main` @ `3688b73` (perf: RepaintBoundary per timeline item) · Branch de trabalho: `feat/ui-ux-overhaul`

## Ambiente de verificação

| Item | Valor |
|---|---|
| Flutter | 3.50.1 stable (Dart 3.14.0) — mesma major usada pelo CI (`subosito/flutter-action`, channel stable) |
| Emulador/dispositivo | **Indisponível** neste ambiente (sem Android SDK, sem clang/cmake/ninja para desktop) |
| Método visual adotado | Golden/widget tests que renderizam PNGs reais (ver `how-to-verify.md`) |
| CI | `build-apk.yml` (analyze → test → APK split-per-abi + universal) |

## `flutter pub get`

OK. 2 dependências ajustadas pelo resolver, 11 pacotes com versões novas incompatíveis com as constraints atuais (nenhum crítico).

## `flutter analyze` (inicial)

**83 issues — todas `info`; 0 errors; 0 warnings.** O CI trata infos como não-fatais (`--no-fatal-infos`).

Distribuição:

| Lint | Ocorrências | Observação |
|---|---|---|
| `deprecated_member_use` (import `flutter/material.dart` → `package:material_ui/material_ui.dart`) | 22 | Migração oficial do Flutter 3.50; o pacote `material_ui` já está no `pubspec` mas os imports não foram migrados |
| `deprecated_member_use` (`RadioListTile.groupValue`/`onChanged` → `RadioGroup`) | 6 | `feature_panel.dart` (5) e `model_picker.dart` (1) |
| `curly_braces_in_flow_control_structures` | 3 | `feature_panel.dart` |
| `use_build_context_synchronously` | 1 | `feature_panel.dart:639` |
| `use_null_aware_elements` | 1 | `common.dart:264` |
| `prefer_interpolation_to_compose_strings` | 1 | `composer.dart:110` |
| `annotate_overrides` | 1 | `test/codex_client_test.dart:19` |
| outros `deprecated_member_use` variados | 48 | idem migração material_ui |

## `flutter test` (inicial)

**129 testes — todos passando** (00:23). 22 arquivos de teste (protocolo, runtime, export, protocolo X11, widgets).

## Estado funcional descoberto durante a leitura do código (evidências de primeira mão)

1. **`StateController.updateShouldNotify` usa `!identical(previous, next)`** (riverpod 3.5.0 / state_notifier). `settings_screen._update()` (linha ~496) e `chat_screen.apply()` (linha ~870) mutam a instância de `AppSettings` **in-place** e reatribuem a mesma referência → **nenhum listener notificado**. Consequência: mudança de tema/acento/idioma exige restart do app (o `ocColorsProvider` e o `ref.watch(settingsProvider)` em `app.dart` não disparam); modelo/esforço alterados pelo chip do chat não persistem (o `ref.listen` de `app.dart:39` também não dispara). O `onboarding_screen.dart:36-44` documenta o padrão correto (clonar antes de mutar).
2. **`app.dart:99-101`**: ternário morto — locale `system` sempre resolve para `pt-BR` (o locale do dispositivo é ignorado e `MaterialApp.locale:` fixa o override).
3. **Zero tratamento de `textScaler`** em toda a `lib/` (grep confirmado).
4. `OcMotion` (design system) **nunca é usado**; `flutter_animate` e `logger` são dependências mortas; `OcColors.lerp` é stub (`t < 0.5 ? this : other`) → troca de tema "salta" sem transição.

## Observações de CI

- `build-apk.yml` dispara em `push` para `main`, `tags v*` e `workflow_dispatch`. **Não** dispara na branch de trabalho — precisará de ajuste (seção 7 da missão).
- Assinatura: keystore commitado (`opencodex-release.jks`) com fingerprint fixo — **não alterar** `android/`.

## Contraste (WCAG) da paleta atual — cálculo na rodada de auditoria

| Par | Dark | Light | AMOLED |
|---|---|---|---|
| textPrimary / background | 15.2 ✅ | 15.0 ✅ | 17.4 ✅ |
| textSecondary / background | 8.0 ✅ | 5.2 ✅ | 8.8 ✅ |
| textTertiary / background | 4.75 ✅ | **2.74 ❌** | 5.06 ✅ |
| textTertiary / surfaceHigh | **4.08 ⚠️** | — | 4.76 ✅ |
| accent (texto pequeno) / background | 6.1 ✅ | **4.00 ❌** | 7.0 ✅ |
| onAccent / accent (botões) | 6.16 ✅ | **4.12 ❌** | 6.16 ✅ |

Falhas de AA concentradas no tema **claro** (e um caso marginal no dark para `textTertiary` sobre `surfaceHigh`).
