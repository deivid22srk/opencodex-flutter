/// UI screenshot harness — renders the main surfaces to real PNGs via
/// `matchesGoldenFile` (run with `flutter test --update-goldens`).
///
/// This is the visual verification method of the UI/UX overhaul: the sandbox
/// has no emulator/Android SDK/desktop toolchain, so golden captures replace
/// screenshots from a device. Fonts (Inter, JetBrains Mono) are loaded from
/// test/goldens/fonts so text renders with the real brand typefaces.
///
/// Overflows: `allowOverflow: true` is used ONLY for captures that document
/// a known bug in the BEFORE state (see docs/ui-ux/01-audit.md). After the
/// corresponding fix lands, the flag must be flipped to strict mode — the
/// test then fails on any RenderFlex overflow (layout regression guard).
///
/// See docs/ui-ux/how-to-verify.md.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:opencodex/application/providers.dart';
import 'package:opencodex/application/session_controller.dart';
import 'package:opencodex/core/config/app_settings.dart';
import 'package:opencodex/core/config/mcp_client.dart';
import 'package:opencodex/core/codex/wire_types.dart';
import 'package:opencodex/design_system/oc_palette.dart';
import 'package:opencodex/design_system/theme.dart';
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
    'MaterialIcons': '${Platform.environment['FLUTTER_ROOT'] ?? ''}'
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
    return Future<McpState>.value(initial.value ?? const McpState(
      servers: <McpServerConfig>[],
      toolCounts: <String, String>{},
    ));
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
  String golden, {
  bool allowOverflow = false,
}) async {
  _configureSurface(tester, size, textScale);
  await tester.pumpWidget(app);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  // Drain layout exceptions so the framework does not abort the test; in
  // strict mode any remaining exception (e.g. RenderFlex overflow) fails.
  Object? exception = tester.takeException();
  while (exception != null) {
    if (!allowOverflow) {
      fail('Layout exception na captura $golden: $exception');
    }
    exception = tester.takeException();
  }
  await expectLater(find.byType(MaterialApp), matchesGoldenFile(golden));
  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
  tester.platformDispatcher.clearTextScaleFactorTestValue();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // Fonts come from test/goldens/fonts (FontLoader) — no network in tests.
    GoogleFonts.config.allowRuntimeFetching = false;
    await loadBrandFonts();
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
      allowOverflow: true, // ANTES: OC-003 overflow do header (vira estrito após correção)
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
      allowOverflow: true, // ANTES: OC-003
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
      allowOverflow: true, // ANTES: OC-003 (pior caso com textScale 2.0)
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
      allowOverflow: true, // ANTES: OC-003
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
      allowOverflow: true, // ANTES: OC-056 ListTile em DecoratedBox (assertion)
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
      allowOverflow: true, // ANTES: OC-056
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
      allowOverflow: true, // ANTES: OC-006 (botões sem Wrap no estado de erro)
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

  testWidgets('files-411-sem-runtime (erro engolido → estado)', (
    tester,
  ) async {
    await _capture(
      tester,
      const Size(411, 900),
      1.0,
      host(location: '/files'),
      'output/files-411.png',
    );
  });
}
