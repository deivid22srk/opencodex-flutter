/// UI screenshot harness — renders the main surfaces to real PNGs via
/// `matchesGoldenFile` (run with `flutter test --update-goldens`).
///
/// This is the visual verification method of the UI/UX overhaul: the sandbox
/// has no emulator/Android SDK/desktop toolchain, so golden captures replace
/// screenshots from a device. Fonts (Inter, JetBrains Mono) are loaded from
/// test/goldens/fonts so text renders with the real brand typefaces.
///
/// Overflow guard: every capture runs in STRICT mode — any RenderFlex
/// overflow (or other layout exception) fails the test. The BEFORE-state
/// captures (docs/ui-ux/screens/before-*) were taken with a temporary
/// tolerance flag that was removed after the fixes landed in round 1
/// (OC-003/005/006/007/023/056).
///
/// See docs/ui-ux/how-to-verify.md.
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:opencodex/application/providers.dart';
import 'package:opencodex/core/codex/codex_client.dart';
import 'package:opencodex/application/session_controller.dart';
import 'package:opencodex/core/config/app_settings.dart';
import 'package:opencodex/core/config/mcp_client.dart';
import 'package:opencodex/core/codex/wire_types.dart';
import 'package:opencodex/design_system/oc_palette.dart';
import 'package:opencodex/design_system/theme.dart';
import 'package:opencodex/presentation/screens/home_screen.dart';
import 'package:opencodex/presentation/widgets/composer.dart';
import 'package:opencodex/presentation/widgets/feature_panel.dart';
import 'package:opencodex/router.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

/// Loads the brand fonts from disk so goldens render real text.
///
/// google_fonts composes the effective family name as `<Family>_<weight>` at
/// runtime (e.g. `Inter_regular`, `Inter_600`, `JetBrainsMono_regular`), so
/// the static weight files are registered under those exact names.
Future<void> loadBrandFonts() async {
  const String dir = 'test/goldens/fonts';
  final Map<String, String> families = <String, String>{
    'Inter_regular': '$dir/Inter-Regular.ttf',
    'Inter_500': '$dir/Inter-Medium.ttf',
    'Inter_600': '$dir/Inter-SemiBold.ttf',
    'Inter_700': '$dir/Inter-Bold.ttf',
    'JetBrainsMono_regular': '$dir/JetBrainsMono-Regular.ttf',
    'JetBrainsMono_500': '$dir/JetBrainsMono-Medium.ttf',
    // Icon font from the Flutter SDK cache (uses-material-design icons).
    'MaterialIcons':
        '${Platform.environment['FLUTTER_ROOT'] ?? ''}'
        '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  };
  for (final MapEntry<String, String> e in families.entries) {
    final File f = File(e.value);
    if (!f.existsSync()) continue;
    final FontLoader loader = FontLoader(e.key)
      ..addFont(
        Future<ByteData>.value(ByteData.view(f.readAsBytesSync().buffer)),
      );
    await loader.load();
  }
}

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

class FakeSessionController extends SessionController {
  FakeSessionController(this.initial);
  final SessionState initial;

  @override
  SessionState build() => initial;

  @override
  Future<void> loadThreads() async {}

  @override
  Future<void> loadArchivedThreads() async {}
}

class FakeRuntimeController extends RuntimeController {
  FakeRuntimeController(this.initial);
  final RuntimeState initial;

  @override
  Future<RuntimeState> build() async => initial;

  // The real start() probes binaries/ffi and hangs in the test env; failing
  // fast lets panels transition to their real error/retry UI (CR-11).
  @override
  Future<CodexClient?> start() async {
    state = AsyncData(
      initial.copyWith(
        status: const RuntimeError('codex binary not found (fake)'),
      ),
    );
    return null;
  }
}

class FakeAccountController extends AccountController {
  @override
  AccountUiState build() => const AccountUiState();
}

class FakeMcpController extends McpController {
  FakeMcpController(this.initial);
  final AsyncValue<McpState> initial;

  @override
  Future<McpState> build() {
    state = initial;
    return Future<McpState>.value(
      initial.value ??
          const McpState(
            servers: <McpServerConfig>[],
            toolCounts: <String, String>{},
          ),
    );
  }
}

// ---------------------------------------------------------------------------
// Host
// ---------------------------------------------------------------------------

ProviderScope host({
  required String location,
  AppSettings? settings,
  OcColors colors = ocDarkColors,
  List<Override> overrides = const <Override>[],
}) {
  final GoRouter router = GoRouter(
    initialLocation: location,
    routes: buildAppRoutes(),
  );
  return ProviderScope(
    overrides: <Override>[
      settingsProvider.overrideWith((Ref ref) => settings ?? AppSettings()),
      ...overrides,
    ],
    child: MaterialApp.router(
      title: 'OpenCodex',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: buildOcTheme(colors),
      supportedLocales: const <Locale>[Locale('pt', 'BR'), Locale('en')],
      locale: const Locale('pt', 'BR'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    ),
  );
}

Override sessionOverride(SessionState state) =>
    sessionProvider.overrideWith(() => FakeSessionController(state));

Override runtimeOverride(RuntimeState state) =>
    runtimeProvider.overrideWith(() => FakeRuntimeController(state));

Override accountOverride() =>
    accountProvider.overrideWith(() => FakeAccountController());

Override mcpOverride(AsyncValue<McpState> value) =>
    mcpProvider.overrideWith(() => FakeMcpController(value));

SessionState fakeThreadsState() {
  final int now = DateTime.now().millisecondsSinceEpoch;
  return SessionState(
    threads: <ThreadSummary>[
      ThreadSummary(
        id: 't1',
        name: 'Refatorar autenticação do painel admin',
        preview: 'Vamos dividir o módulo em serviços menores…',
        updatedAt: now - 2 * 60 * 1000,
      ),
      ThreadSummary(
        id: 't2',
        name: 'Fix crash no composer com imagem longa',
        preview: 'O chip de anexo quebra quando o nome do arquivo…',
        updatedAt: now - 3 * 60 * 60 * 1000,
      ),
      ThreadSummary(
        id: 't3',
        name: 'Documentar deploy do runtime proot',
        preview: 'Escrever guia com os 6 passos do instalador…',
        updatedAt: now - 26 * 60 * 60 * 1000,
      ),
    ],
  );
}

void _configureSurface(WidgetTester tester, Size logical, double textScale) {
  tester.view.physicalSize = logical;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
}

Future<void> _capture(
  WidgetTester tester,
  Size size,
  double textScale,
  Widget app,
  String golden,
) async {
  _configureSurface(tester, size, textScale);
  await tester.pumpWidget(app);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  // Strict layout guard: ANY remaining exception (RenderFlex overflow etc.)
  // fails the capture.
  Object? exception = tester.takeException();
  while (exception != null) {
    fail('Layout exception na captura $golden: $exception');
  }
  await expectLater(find.byType(MaterialApp), matchesGoldenFile(golden));
  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
  tester.platformDispatcher.clearTextScaleFactorTestValue();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // Fonts come from test/goldens/fonts (FontLoader) — no network needed:
    // google_fonts' fetch attempts fail (printed, non-fatal) and the engine
    // resolves the <Family>_<weight> families registered below.
    await loadBrandFonts();
  });

  testWidgets('composer-320 (chips + send sem overflow)', (tester) async {
    _configureSurface(tester, const Size(320, 700), 1.0);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          settingsProvider.overrideWith((Ref ref) => AppSettings()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildOcTheme(ocDarkColors),
          supportedLocales: const <Locale>[Locale('pt', 'BR'), Locale('en')],
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          home: Scaffold(
            backgroundColor: ocDarkColors.background,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                top: false,
                child: Composer(
                  turnActive: false,
                  onSend: (_) {},
                  onStop: () {},
                  onSlashCommand: (_) {},
                  trailingChips: <Widget>[
                    ActionChip(
                      label: const Text(
                        'gpt-5-codex-2025-preview · high',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    Object? exception = tester.takeException();
    while (exception != null) {
      fail('Layout exception na captura composer-320: $exception');
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('output/composer-320.png'),
    );
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  testWidgets('feature-panel-411 (sheet com runtime offline)', (tester) async {
    _configureSurface(tester, const Size(411, 800), 1.0);
    await tester.pumpWidget(
      host(
        location: '/',
        overrides: <Override>[
          runtimeOverride(const RuntimeState(status: RuntimeError('offline'))),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final BuildContext ctx = tester.element(find.byType(HomeScreen));
    // ignore: unawaited_futures
    showFeaturePanel(ctx, initialTab: 0);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    Object? exception = tester.takeException();
    while (exception != null) {
      fail('Layout exception na captura feature-panel-411: $exception');
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('output/feature-panel-411.png'),
    );
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  testWidgets('home-320 (tela pequena, overflow check)', (tester) async {
    await _capture(
      tester,
      const Size(320, 800),
      1.0,
      host(
        location: '/',
        overrides: <Override>[
          sessionOverride(fakeThreadsState()),
          runtimeOverride(const RuntimeState(status: RuntimeRunning())),
          accountOverride(),
        ],
      ),
      'output/home-320.png',
    );
  });

  testWidgets('home-411', (tester) async {
    await _capture(
      tester,
      const Size(411, 900),
      1.0,
      host(
        location: '/',
        overrides: <Override>[
          sessionOverride(fakeThreadsState()),
          runtimeOverride(const RuntimeState(status: RuntimeRunning())),
          accountOverride(),
        ],
      ),
      'output/home-411.png',
    );
  });

  testWidgets('home-411-textScale-2.0', (tester) async {
    await _capture(
      tester,
      const Size(411, 900),
      2.0,
      host(
        location: '/',
        overrides: <Override>[
          sessionOverride(fakeThreadsState()),
          runtimeOverride(const RuntimeState(status: RuntimeRunning())),
          accountOverride(),
        ],
      ),
      'output/home-411-scale2.png',
    );
  });

  testWidgets('home-wide-rail (900x700)', (tester) async {
    await _capture(
      tester,
      const Size(900, 700),
      1.0,
      host(
        location: '/',
        overrides: <Override>[
          sessionOverride(fakeThreadsState()),
          runtimeOverride(const RuntimeState(status: RuntimeRunning())),
          accountOverride(),
        ],
      ),
      'output/home-wide.png',
    );
  });

  testWidgets('settings-411-dark', (tester) async {
    await _capture(
      tester,
      const Size(411, 900),
      1.0,
      host(
        location: '/settings',
        colors: ocDarkColors,
        overrides: <Override>[accountOverride()],
      ),
      'output/settings-411-dark.png',
    );
  });

  testWidgets('settings-411-light (contraste WCAG)', (tester) async {
    await _capture(
      tester,
      const Size(411, 900),
      1.0,
      host(
        location: '/settings',
        colors: ocLightColors,
        overrides: <Override>[accountOverride()],
      ),
      'output/settings-411-light.png',
    );
  });

  testWidgets('runtime-411-erro (estado de erro)', (tester) async {
    await _capture(
      tester,
      const Size(411, 900),
      1.0,
      host(
        location: '/runtime',
        overrides: <Override>[
          runtimeOverride(
            const RuntimeState(
              status: RuntimeError('Falha ao iniciar o rootfs: exit 1'),
              logs: <String>[
                '[proot] mount /dev',
                '[proot] chroot /data/…/rootfs',
                'codex: command not found',
              ],
            ),
          ),
        ],
      ),
      'output/runtime-411-erro.png',
    );
  });

  testWidgets('mcp-411-loading', (tester) async {
    await _capture(
      tester,
      const Size(411, 900),
      1.0,
      host(
        location: '/mcp',
        overrides: <Override>[
          mcpOverride(const AsyncValue<McpState>.loading()),
        ],
      ),
      'output/mcp-411-loading.png',
    );
  });

  testWidgets('mcp-411-dados', (tester) async {
    await _capture(
      tester,
      const Size(411, 900),
      1.0,
      host(
        location: '/mcp',
        overrides: <Override>[
          mcpOverride(
            AsyncValue<McpState>.data(
              McpState(
                servers: <McpServerConfig>[
                  McpServerConfig(
                    id: 's1',
                    name: 'context7',
                    url: 'https://mcp.context7.com/sse',
                  ),
                ],
                toolCounts: <String, String>{'s1': 'ok'},
              ),
            ),
          ),
        ],
      ),
      'output/mcp-411-dados.png',
    );
  });

  testWidgets('files-411-sem-runtime (erro engolido → estado)', (tester) async {
    await _capture(
      tester,
      const Size(411, 900),
      1.0,
      host(location: '/files'),
      'output/files-411.png',
    );
  });
}
