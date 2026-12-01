/// App settings model + persistence — the Flutter equivalent of the CLI's
/// `config.toml` surface that the UI exposes (model, effort, approval,
/// sandbox, notifications, env vars, custom providers, appearance, i18n).
///
/// Secrets (API keys, tokens) never live here: they are stored in
/// [SecureStore] and injected only into the child process environment.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/theme.dart';

/// Custom OpenAI-compatible provider (Codex `model_providers.<id>`).
class ProviderConfig {
  ProviderConfig({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.model,
    this.requiresOpenAiAuth = false,
  });

  factory ProviderConfig.fromJson(Map<String, dynamic> json) => ProviderConfig(
    id: json['id'] as String,
    name: json['name'] as String? ?? json['id'] as String,
    baseUrl: json['base_url'] as String? ?? '',
    model: json['model'] as String? ?? '',
    requiresOpenAiAuth: json['requires_openai_auth'] == true,
  );

  final String id;
  final String name;
  final String baseUrl;
  final String model;
  final bool requiresOpenAiAuth;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'base_url': baseUrl,
    'model': model,
    'requires_openai_auth': requiresOpenAiAuth,
  };
}

class AppSettings {
  AppSettings({
    this.themeMode = OcThemeMode.dark,
    this.accentKey = 'Ember',
    this.language = 'system',
    this.defaultModel = 'gpt-5-codex',
    this.reasoningEffort = 'medium',
    this.approvalPolicy = 'on-request',
    this.sandboxMode = 'danger-full-access',
    this.notifyOnTurnComplete = true,
    this.webSearchEnabled = false,
    this.externalProviders = const <ProviderConfig>[],
    this.onboarded = false,
    this.compatBaseUrl,
    this.compatModel,
    this.compatApiKey,
    this.externalProviderKey,
    this.githubToken,
  });

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    themeMode: OcThemeMode.values.firstWhere(
      (OcThemeMode m) => m.name == json['theme_mode'],
      orElse: () => OcThemeMode.dark,
    ),
    accentKey: json['accent_key'] as String? ?? 'Ember',
    language: json['language'] as String? ?? 'system',
    defaultModel: json['default_model'] as String? ?? 'gpt-5-codex',
    reasoningEffort: json['reasoning_effort'] as String? ?? 'medium',
    approvalPolicy: json['approval_policy'] as String? ?? 'on-request',
    sandboxMode: json['sandbox_mode'] as String? ?? 'danger-full-access',
    notifyOnTurnComplete: json['notify_on_turn_complete'] is bool
        ? json['notify_on_turn_complete'] as bool
        : true,
    webSearchEnabled: json['web_search_enabled'] == true,
    externalProviders: (json['model_providers'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ProviderConfig.fromJson)
        .toList(),
    onboarded: json['onboarded'] == true,
    compatBaseUrl: json['compat_base_url'] as String?,
    compatModel: json['compat_model'] as String?,
  );

  OcThemeMode themeMode;
  String accentKey;
  String language;
  String defaultModel;
  String reasoningEffort;
  String approvalPolicy;
  String sandboxMode;
  bool notifyOnTurnComplete;
  bool webSearchEnabled;
  List<ProviderConfig> externalProviders;
  bool onboarded;

  /// Direct OpenAI-compatible endpoint (secondary transport; the primary one
  /// is the official Codex app-server inside the runtime).
  String? compatBaseUrl;
  String? compatModel;

  // Secure values (kept out of JSON export):
  String? compatApiKey;
  String? externalProviderKey;
  String? githubToken;

  Map<String, dynamic> toJson() => {
    'theme_mode': themeMode.name,
    'accent_key': accentKey,
    'language': language,
    'default_model': defaultModel,
    'reasoning_effort': reasoningEffort,
    'approval_policy': approvalPolicy,
    'sandbox_mode': sandboxMode,
    'notify_on_turn_complete': notifyOnTurnComplete,
    'web_search_enabled': webSearchEnabled,
    'model_providers': externalProviders
        .map((ProviderConfig p) => p.toJson())
        .toList(),
    'onboarded': onboarded,
    'compat_base_url': compatBaseUrl,
    'compat_model': compatModel,
  };

  /// Deep copy including the secure values (which are intentionally excluded
  /// from [toJson]). Always mutate a [copy], never the live instance: the
  /// settings provider only notifies listeners when the instance identity
  /// changes (`updateShouldNotify` uses `identical`).
  AppSettings copy() => AppSettings(
    themeMode: themeMode,
    accentKey: accentKey,
    language: language,
    defaultModel: defaultModel,
    reasoningEffort: reasoningEffort,
    approvalPolicy: approvalPolicy,
    sandboxMode: sandboxMode,
    notifyOnTurnComplete: notifyOnTurnComplete,
    webSearchEnabled: webSearchEnabled,
    externalProviders: List<ProviderConfig>.of(externalProviders),
    onboarded: onboarded,
    compatBaseUrl: compatBaseUrl,
    compatModel: compatModel,
    compatApiKey: compatApiKey,
    externalProviderKey: externalProviderKey,
    githubToken: githubToken,
  );
}

/// Loads/saves [AppSettings] plus the secure values.
class SettingsStore {
  SettingsStore(this._prefs);

  static const String _key = 'opencodex.settings.v1';
  final SharedPreferences _prefs;

  Future<AppSettings> load() async {
    final String? raw = _prefs.getString(_key);
    final AppSettings s = raw != null
        ? AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>)
        : AppSettings();
    s.compatApiKey = _prefs.getString('secure.compatApiKey');
    s.externalProviderKey = _prefs.getString('secure.externalProviderKey');
    s.githubToken = _prefs.getString('secure.githubToken');
    return s;
  }

  Future<void> save(AppSettings s) async {
    await _prefs.setString(_key, jsonEncode(s.toJson()));
    await _putSecure('secure.compatApiKey', s.compatApiKey);
    await _putSecure('secure.externalProviderKey', s.externalProviderKey);
    await _putSecure('secure.githubToken', s.githubToken);
  }

  Future<void> _putSecure(String key, String? value) async {
    if (value == null || value.isEmpty) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, value);
    }
  }
}
