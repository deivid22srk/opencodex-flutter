import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/application/providers.dart';
import 'package:opencodex/core/config/app_settings.dart';
import 'package:opencodex/design_system/oc_palette.dart';
import 'package:opencodex/design_system/theme.dart';
import 'package:opencodex/l10n/app_strings.dart';
import 'package:opencodex/presentation/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Widget host(Widget child, AppSettings settings) {
    return ProviderScope(
      overrides: [settingsProvider.overrideWith((Ref ref) => settings)],
      child: MaterialApp(
        theme: buildOcTheme(ocDarkColors),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        locale: const Locale('pt', 'BR'),
        home: Scaffold(body: child),
      ),
    );
  }

  testWidgets('EmptyState renders pt-BR strings', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        const EmptyState(title: 'Vamos começar', body: 'corpo'),
        AppSettings(),
      ),
    );
    expect(find.text('Vamos começar'), findsOneWidget);
    expect(find.text('corpo'), findsOneWidget);
  });

  testWidgets('ThreadTile shows title and subtitle', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      host(
        const ThreadTile(title: 'Fix login bug', subtitle: '2 h'),
        AppSettings(),
      ),
    );
    expect(find.text('Fix login bug'), findsOneWidget);
    expect(find.text('2 h'), findsOneWidget);
  });

  testWidgets('StatusChip renders label with dot', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(const StatusChip(label: 'Ligado'), AppSettings()),
    );
    expect(find.text('Ligado'), findsOneWidget);
  });

  testWidgets('AppStrings falls back to en for unknown keys', (
    WidgetTester tester,
  ) async {
    final AppStrings en = AppStrings.en;
    expect(en.get('nonexistent.key'), 'nonexistent.key');
    expect(en.appName, 'OpenCodex');
    final AppStrings pt = AppStrings.pt;
    expect(pt.appName, 'OpenCodex');
  });
}
