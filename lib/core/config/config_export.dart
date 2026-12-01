/// Configuration import/export — the Flutter equivalent of the CLI's
/// `config.toml` shareability. The canonical persisted form is the settings
/// JSON (secrets excluded); [AppSettingsToml] renders/parses the subset of
/// `config.toml` keys the UI manages so users can copy it in and out of a
/// real Codex setup.
///
/// Everything here is pure (no Flutter), so it is unit tested directly.
library;

import 'app_settings.dart';

class AppSettingsToml {
  AppSettingsToml._();

  /// Renders the settings the UI owns as a `config.toml`-shaped string.
  /// Secrets (API keys, GitHub token) are deliberately omitted.
  static String export(AppSettings s) {
    final List<String> lines = <String>[
      '# OpenCodex Flutter — config export',
      '# Import this file in Settings > Advanced > Import config.',
      'model = ${_str(s.defaultModel)}',
      'model_reasoning_effort = ${_str(s.reasoningEffort)}',
      'approval_policy = ${_str(s.approvalPolicy)}',
      'sandbox_mode = ${_str(s.sandboxMode)}',
    ];
    if (s.webSearchEnabled) lines.add('web_search = true');
    for (final ProviderConfig p in s.externalProviders) {
      lines
        ..add('')
        ..add('[model_providers.${_bareKey(p.id)}]')
        ..add('name = ${_str(p.name)}')
        ..add('base_url = ${_str(p.baseUrl)}')
        ..add('model = ${_str(p.model)}');
      if (p.requiresOpenAiAuth) lines.add('requires_openai_auth = true');
    }
    return '${lines.join('\n')}\n';
  }

  /// Parses the keys [export] produces, returning only the fields actually
  /// present (so callers can merge without clobbering unrelated settings).
  /// Unknown keys are ignored; malformed lines never throw.
  static ConfigImport parse(String toml) {
    String? model;
    String? effort;
    String? approval;
    String? sandbox;
    bool? webSearch;
    String? section;
    final Map<String, Map<String, String>> providers =
        <String, Map<String, String>>{};

    for (final String rawLine in toml.split('\n')) {
      final String line = _stripComment(rawLine).trim();
      if (line.isEmpty) continue;
      if (line.startsWith('[') && line.endsWith(']')) {
        final String header = line.substring(1, line.length - 1).trim();
        const String prefix = 'model_providers.';
        section = header.startsWith(prefix)
            ? header.substring(prefix.length).trim()
            : null;
        if (section != null) providers[section] = <String, String>{};
        continue;
      }
      final int eq = line.indexOf('=');
      if (eq <= 0) continue;
      final String key = line.substring(0, eq).trim();
      final String value = _unquote(line.substring(eq + 1).trim());
      if (value.isEmpty) continue;
      switch (section) {
        case null:
          switch (key) {
            case 'model':
              model = value;
            case 'model_reasoning_effort':
              effort = value;
            case 'approval_policy':
              approval = value;
            case 'sandbox_mode':
              sandbox = value;
            case 'web_search':
              webSearch = value == 'true';
          }
        default:
          providers[section!]![key] = value;
      }
    }

    return ConfigImport(
      model: model,
      effort: effort,
      approvalPolicy: approval,
      sandboxMode: sandbox,
      webSearch: webSearch,
      providers: providers.entries
          .map(
            (MapEntry<String, Map<String, String>> e) => ProviderConfig(
              id: e.key,
              name: e.value['name'] ?? e.key,
              baseUrl: e.value['base_url'] ?? '',
              model: e.value['model'] ?? '',
              requiresOpenAiAuth: e.value['requires_openai_auth'] == 'true',
            ),
          )
          .toList(growable: false),
    );
  }

  static String _str(String v) => '"${v.replaceAll('"', r'\"')}"';

  static String _bareKey(String id) {
    final bool simple = RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id);
    return simple ? id : '"${id.replaceAll('"', r'\"')}"';
  }

  static String _stripComment(String line) {
    bool inString = false;
    for (int i = 0; i < line.length; i++) {
      final String ch = line[i];
      if (ch == '"') inString = !inString;
      if (ch == '#' && !inString) return line.substring(0, i);
    }
    return line;
  }

  static String _unquote(String v) {
    if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
      return v.substring(1, v.length - 1).replaceAll(r'\"', '"');
    }
    return v;
  }
}

/// Result of parsing an imported config; null fields mean "not present".
class ConfigImport {
  const ConfigImport({
    this.model,
    this.effort,
    this.approvalPolicy,
    this.sandboxMode,
    this.webSearch,
    this.providers = const <ProviderConfig>[],
  });

  final String? model;
  final String? effort;
  final String? approvalPolicy;
  final String? sandboxMode;
  final bool? webSearch;
  final List<ProviderConfig> providers;

  bool get isEmpty =>
      model == null &&
      effort == null &&
      approvalPolicy == null &&
      sandboxMode == null &&
      webSearch == null &&
      providers.isEmpty;

  /// Applies this import on top of [base], returning the merged settings.
  AppSettings applyTo(AppSettings base) {
    if (model != null) base.defaultModel = model!;
    if (effort != null) base.reasoningEffort = effort!;
    if (approvalPolicy != null) base.approvalPolicy = approvalPolicy!;
    if (sandboxMode != null) base.sandboxMode = sandboxMode!;
    if (webSearch != null) base.webSearchEnabled = webSearch!;
    if (providers.isNotEmpty) base.externalProviders = providers;
    return base;
  }
}
