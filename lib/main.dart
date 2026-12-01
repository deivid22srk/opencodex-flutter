import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'application/providers.dart';
import 'core/config/app_settings.dart';
import 'core/runtime/foreground_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final AppSettings settings = await SettingsStore(prefs).load();

  // Android: platform → Dart bridge for the notification permission dialog.
  const MethodChannel runtimeChannel = MethodChannel(
    'opencodex/runtime_service',
  );
  runtimeChannel.setMethodCallHandler((MethodCall call) async {
    if (call.method == 'notificationPermissionResult') {
      RuntimeForegroundService.handlePermissionResult(call.arguments);
    }
    return null;
  });

  runApp(
    ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((Ref ref) => settings),
      ],
      child: const OpenCodexApp(),
    ),
  );
}
