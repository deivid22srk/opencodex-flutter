/// Android foreground service bridge — keeps the app process alive during
/// setup downloads and agent turns (port of the original `RuntimeService`).
///
/// On non-Android platforms every call is a no-op.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:logger/logger.dart';

final Logger _log = Logger(
  printer: PrettyPrinter(methodCount: 0, colors: false),
);

class RuntimeForegroundService {
  RuntimeForegroundService._();

  static const MethodChannel _channel = MethodChannel(
    'opencodex/runtime_service',
  );
  static bool _running = false;
  static bool get running => _running;

  static final StreamController<bool> _permission =
      StreamController<bool>.broadcast();

  /// Stream emitting the result of the POST_NOTIFICATIONS permission dialog.
  static Stream<bool> get notificationPermissionResult => _permission.stream;

  /// Starts the foreground service (notification + partial wake lock).
  /// Safe to call repeatedly; only the first call does anything.
  static Future<void> start() async {
    if (_running) return;
    try {
      await _channel.invokeMethod<bool>('startRuntimeService');
      _running = true;
    } on PlatformException catch (e) {
      _log.w('foreground service start failed: ${e.message}');
    } on MissingPluginException {
      // Desktop/tests: no-op.
    }
  }

  /// Stops the foreground service. Safe to call repeatedly.
  static Future<void> stop() async {
    if (!_running) return;
    try {
      await _channel.invokeMethod<bool>('stopRuntimeService');
    } on PlatformException catch (e) {
      _log.w('foreground service stop failed: ${e.message}');
    } on MissingPluginException {
      // ignore
    }
    _running = false;
  }

  /// Requests POST_NOTIFICATIONS on Android 13+; resolves [granted] via
  /// [notificationPermissionResult] when the system dialog is shown.
  static Future<bool> requestNotificationPermission() async {
    try {
      final bool granted =
          await _channel.invokeMethod<bool>('requestNotificationPermission') ??
          false;
      return granted;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return true;
    }
  }

  /// Called from the platform side (MainActivity) when the dialog resolves.
  /// Wired in main.dart; Dart code listens via [notificationPermissionResult].
  static void handlePermissionResult(Object? granted) {
    _permission.add(granted == true);
  }
}
