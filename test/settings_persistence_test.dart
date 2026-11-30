import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:opencodex/core/config/app_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test(
    'onboarded flag survives a cold start (SettingsStore round trip)',
    () async {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SettingsStore store = SettingsStore(prefs);

      final AppSettings firstRun = await store.load();
      expect(firstRun.onboarded, isFalse);

      final AppSettings afterOnboarding = AppSettings.fromJson(
        firstRun.toJson(),
      )..onboarded = true;
      await store.save(afterOnboarding);

      // Simulate killing and reopening the app: a brand new store reads prefs.
      final SharedPreferences reloadedPrefs =
          await SharedPreferences.getInstance();
      final AppSettings secondRun = await SettingsStore(reloadedPrefs).load();
      expect(secondRun.onboarded, isTrue);
    },
  );

  test('settings mutated in place are persisted when saved', () async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final SettingsStore store = SettingsStore(prefs);
    final AppSettings settings = await store.load();
    settings
      ..defaultModel = 'gpt-5-codex'
      ..reasoningEffort = 'high';
    await store.save(settings);

    final AppSettings reloaded = await store.load();
    expect(reloaded.defaultModel, 'gpt-5-codex');
    expect(reloaded.reasoningEffort, 'high');
  });
}
