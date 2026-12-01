# Como verificar visualmente (ambiente sem emulador)

## Contexto do ambiente

Este ambiente **não tem**: emulador/dispositivo Android, Android SDK, nem toolchain de desktop Linux (clang/cmake/ninja ausentes). Portanto `flutter run -d linux/-d chrome` e `flutter build web` não são opções: o app usa `dart:ffi`/`dart:io` (proot, transport do app-server), que não compila para web.

## Método adotado: golden/widget tests renderizando PNGs reais

Fontes carregadas no teste via `FontLoader` (Inter + JetBrains Mono, OFL) para renderizar texto real — não o blocos "Ahem" do flutter_tester.

```bash
# renderizar/atualizar todas as capturas (escreve PNGs em test/goldens/output/)
flutter test --update-goldens test/goldens/ui_screenshots_test.dart

# conferir que as capturas batem (regressão visual)
flutter test test/goldens/ui_screenshots_test.dart
```

**Tolerância do comparador (documentada):** comparação pixel-exata não é portável
entre sandbox e runner de CI (anti-aliasing de fonte difere). `test/flutter_test_config.dart`
instala um comparador que ignora os 3 bits baixos de cada canal (ruído de AA) e aceita
até **6%** de pixels diferentes — o que continua capturando regressões reais (widget
sumido, cor trocada, layout deslocado), que tipicamente divergem em >10%. A guarda de
**overflow de RenderFlex é 100% estrita** (qualquer exceção de layout falha o teste).

O harness (`test/goldens/ui_screenshots_test.dart`) renderiza as principais superfícies em três fatores de forma:

| Captura | Largura × altura | O quê valida |
|---|---|---|
| `home-320` | 320×800 (textScale 1.0) | header da home sem overflow em tela pequena |
| `home-411` | 411×900 | densidade padrão de celular |
| `home-411-scale2` | 411×900 (textScaler 2.0) | escala de fonte do sistema |
| `home-wide` | 900×700 (rail) | layout de painéis wide |
| `settings-411-dark` / `settings-411-light` | 411×900 | seções, segmented denso, seletor de acento (44dp + Semantics) |
| `runtime-411-erro` | 411×900 | status card em estado de erro (botões em Wrap) |
| `mcp-411-loading` / `mcp-411-dados` | 411×900 | loading e dados com AsyncValue |
| `files-411` | 411×900 | estados de erro/vazio |
| `composer-320` | 320×700 | composer + chips longos sem overflow |
| `feature-panel-411` | 411×800 | sheet principal (estado offline) |

Os PNGs das rodadas são copiados para `docs/ui-ux/screens/` (`before-*.png` / `after-*.png`) para comparação no PR.

## Limitações documentadas

- Interações (scroll/teclado/anim longas) são cobertas por widget tests comportamentais, não por golden.
- O `flutter_tester` não roda proot/ffi — telas que dependem de runtime real são capturadas com providers fakes (estados determinísticos: idle/erro/vazio/loading).
- O build final (APK + assinatura) é validado pelo `build-apk.yml` no GitHub Actions — rodar `flutter build apk` localmente não é possível aqui (sem Android SDK).
