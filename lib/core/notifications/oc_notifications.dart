/// Turn/approval notifications — port of `FeatureNotifications.kt`.
/// Privacy rule kept: no command text, token, key or file path in the body.
library;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:logger/logger.dart';

final Logger _log = Logger(
  printer: PrettyPrinter(methodCount: 0, colors: false),
);

class OcNotifications {
  OcNotifications._();
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static const int _turnCompletedId = 1201;
  static const int _approvalId = 1202;

  static Future<void> init() async {
    if (_ready) return;
    try {
      const AndroidInitializationSettings android =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const InitializationSettings settings = InitializationSettings(
        android: android,
      );
      await _plugin.initialize(settings: settings);
      _ready = true;
    } catch (e) {
      _log.w('notifications init failed: $e');
    }
  }

  static Future<bool> _areEnabled() async {
    try {
      final bool? enabled = await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.areNotificationsEnabled();
      return enabled ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Fired when a turn finishes: status `completed` | `interrupted` | other.
  static Future<void> showTurnCompleted(String status) async {
    if (!_ready || !await _areEnabled()) return;
    final String body = switch (status) {
      'completed' => 'O turno terminou.',
      'interrupted' => 'O turno foi interrompido.',
      _ => 'O turno falhou.',
    };
    await _show(_turnCompletedId, 'Codex', body);
  }

  /// Fired when an approval request arrives while the app is usable.
  static Future<void> showApprovalPending(String kindLabel) async {
    if (!_ready || !await _areEnabled()) return;
    await _show(
      _approvalId,
      'Aprovação pendente',
      'O Codex pediu permissão ($kindLabel). Decida no app.',
    );
  }

  static Future<void> _show(int id, String title, String body) async {
    try {
      const AndroidNotificationDetails android = AndroidNotificationDetails(
        'opencodex_events',
        'Eventos do Codex',
        channelDescription: 'Fim de turno e aprovações pendentes',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      );
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(android: android),
      );
    } catch (e) {
      _log.w('notification show failed: $e');
    }
  }
}
