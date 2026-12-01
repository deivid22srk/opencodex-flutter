/// Codex app-server integration for local skills and the plugin catalog.
///
/// The wire methods match the pinned app-server protocol. Skills are read from
/// `skills/list` with a read-only SKILL.md fallback for older servers. Plugin
/// discovery and lifecycle always go through the app-server; this module does
/// not fabricate a marketplace or install plugins itself.
library;

import 'dart:convert';
import 'dart:io';

import '../codex/codex_client.dart';
import '../codex/wire_types.dart';

class CustomizeSkill {
  const CustomizeSkill({
    required this.id,
    required this.name,
    required this.description,
    required this.scope,
    this.path,
    this.enabled = true,
    this.displayName,
    this.fromDisk = false,
  });

  final String id;
  final String name;
  final String description;
  final String scope;
  final String? path;
  final bool enabled;
  final String? displayName;
  final bool fromDisk;

  String get title =>
      displayName?.trim().isNotEmpty == true ? displayName!.trim() : name;

  CustomizeSkill copyWith({bool? enabled}) => CustomizeSkill(
    id: id,
    name: name,
    description: description,
    scope: scope,
    path: path,
    enabled: enabled ?? this.enabled,
    displayName: displayName,
    fromDisk: fromDisk,
  );
}

class CustomizePlugin {
  const CustomizePlugin({
    required this.id,
    required this.name,
    required this.marketplaceName,
    this.marketplacePath,
    this.displayName,
    this.description,
    this.remotePluginId,
    this.installed = false,
    this.enabled = false,
    this.availability,
    this.installPolicy,
  });

  final String id;
  final String name;
  final String marketplaceName;
  final String? marketplacePath;
  final String? displayName;
  final String? description;
  final String? remotePluginId;
  final bool installed;
  final bool enabled;
  final String? availability;
  final String? installPolicy;

  String get title =>
      displayName?.trim().isNotEmpty == true ? displayName!.trim() : name;
  String get identity =>
      remotePluginId?.isNotEmpty == true ? remotePluginId! : id;
  bool get canInstall =>
      !installed &&
      availability?.toUpperCase() != 'DISABLED_BY_ADMIN' &&
      installPolicy?.toUpperCase() != 'NOT_AVAILABLE';
}

class CustomizeRepository {
  CustomizeRepository({required this.client, required this.rootfs});

  static const String workspace = '/root/workspace';
  static const int searchLimit = 16;

  final CodexClient client;
  final Directory rootfs;

  List<CustomizeSkill> skills = <CustomizeSkill>[];
  List<CustomizePlugin> plugins = <CustomizePlugin>[];
  List<CustomizePlugin> searchResults = <CustomizePlugin>[];
  bool skillsFromDisk = false;
  String? diagnostic;
  int _searchSequence = 0;

  Future<void> refresh() async {
    diagnostic = null;
    await _refreshSkills();
    await _refreshPlugins();
  }

  Future<void> _refreshSkills() async {
    try {
      final Object? result = await client.request(
        'skills/list',
        <String, dynamic>{
          'cwds': <String>[workspace],
        },
      );
      final Map<String, dynamic> root = _map(result);
      final List<CustomizeSkill> parsed = <CustomizeSkill>[];
      for (final dynamic entry in _list(root['data'])) {
        final Map<String, dynamic> item = _map(entry);
        for (final dynamic raw in _list(item['skills'])) {
          final CustomizeSkill? skill = _parseSkill(raw);
          if (skill != null) parsed.add(skill);
        }
      }
      skills = _dedupeSkills(parsed);
      skillsFromDisk = false;
    } on RpcException catch (error) {
      if (error.code == -32601 ||
          error.message.toLowerCase().contains('method not found') ||
          error.message.toLowerCase().contains('unsupported')) {
        skills = _readSkillsFromDisk();
        skillsFromDisk = true;
        if (skills.isEmpty) {
          diagnostic = 'Este Codex não oferece skills/list e nenhum SKILL.md foi encontrado no ambiente.';
        }
      } else {
        diagnostic = 'Não foi possível carregar skills: ${error.message}';
      }
    } catch (error) {
      diagnostic = 'Não foi possível carregar skills: $error';
    }
  }

  Future<void> _refreshPlugins() async {
    try {
      final Object? result = await client.request(
        'plugin/list',
        <String, dynamic>{
          'cwds': <String>[workspace],
        },
      );
      plugins = _parsePluginMarketplaces(result);
      // Installed list is authoritative when this server supports the method.
      try {
        final Object? installed = await client.request(
          'plugin/installed',
          <String, dynamic>{
            'cwds': <String>[workspace],
          },
        );
        final List<CustomizePlugin> installedRows = _parsePluginMarketplaces(
          installed,
        );
        final Set<String> ids = installedRows
            .where((CustomizePlugin plugin) => plugin.installed)
            .map((CustomizePlugin plugin) => plugin.identity)
            .toSet();
        if (ids.isNotEmpty) {
          plugins = plugins
              .map(
                (CustomizePlugin plugin) => ids.contains(plugin.identity)
                    ? CustomizePlugin(
                        id: plugin.id,
                        name: plugin.name,
                        marketplaceName: plugin.marketplaceName,
                        marketplacePath: plugin.marketplacePath,
                        displayName: plugin.displayName,
                        description: plugin.description,
                        remotePluginId: plugin.remotePluginId,
                        installed: true,
                        enabled: plugin.enabled,
                        availability: plugin.availability,
                        installPolicy: plugin.installPolicy,
                      )
                    : plugin,
              )
              .toList();
        }
      } on RpcException catch (error) {
        if (error.code != -32601) rethrow;
      }
    } catch (error) {
      diagnostic = _pluginCatalogError(error);
      // The remote catalog can time out while locally installed plugins remain
      // available. Load those independently so the tab is still useful.
      try {
        final Object? installed = await client.request(
          'plugin/installed',
          <String, dynamic>{
            'cwds': <String>[workspace],
          },
        );
        plugins = _parsePluginMarketplaces(installed)
            .where((CustomizePlugin plugin) => plugin.installed)
            .toList();
      } catch (_) {
        // Keep the catalog diagnostic; the installed list is only a fallback.
      }
    }
  }

  String _pluginCatalogError(Object error) {
    if (error is RpcException && error.code == -1) {
      return 'O catálogo remoto do Codex não respondeu em 60 s. Ele usa sua '
          'sessão Codex/ChatGPT; o token GitHub autentica Git e não é usado '
          'para listar plugins. Não é necessário configurar um servidor MCP.';
    }
    return 'Catálogo de plugins indisponível: $error';
  }

  Future<void> searchPlugins(String term, {int? sequence}) async {
    final String query = term.trim();
    final int requestSequence = sequence ?? _searchSequence + 1;
    _searchSequence = requestSequence;
    if (query.isEmpty) {
      searchResults = <CustomizePlugin>[];
      return;
    }
    searchResults = <CustomizePlugin>[];
    final Object? result = await client.request(
      'plugin/search',
      <String, dynamic>{
        'searchTerm': query,
        'scope': 'global',
        'cwds': <String>[workspace],
        'limit': searchLimit,
      },
    );
    final List<CustomizePlugin> found = <CustomizePlugin>[];
    for (final dynamic hit in _list(_map(result)['data'])) {
      final Map<String, dynamic> row = _map(hit);
      final String market = _string(row['marketplaceName']) ?? '';
      final String? marketPath = _string(row['marketplacePath']);
      final CustomizePlugin? plugin = _parsePlugin(
        row['plugin'],
        marketplaceName: market,
        marketplacePath: marketPath,
      );
      if (plugin != null) found.add(plugin);
    }
    if (requestSequence == _searchSequence) searchResults = found;
  }

  Future<void> install(CustomizePlugin plugin) async {
    await client.request('plugin/install', <String, dynamic>{
      if (plugin.marketplacePath != null)
        'marketplacePath': plugin.marketplacePath
      else
        'remoteMarketplaceName': plugin.marketplaceName,
      'pluginName': plugin.name,
      'installAttemptId': 'flutter-${DateTime.now().millisecondsSinceEpoch}',
    });
    await refresh();
  }

  Future<void> uninstall(CustomizePlugin plugin) async {
    await client.request('plugin/uninstall', <String, dynamic>{
      'pluginId': plugin.id,
    });
    await refresh();
  }

  Future<void> setSkillEnabled(CustomizeSkill skill, bool enabled) async {
    if (skillsFromDisk) {
      throw StateError(
        'Este servidor não oferece skills/config/write. A lista local é somente leitura.',
      );
    }
    await client.request('skills/config/write', <String, dynamic>{
      if (skill.path != null) 'path': skill.path else 'name': skill.name,
      'enabled': enabled,
    });
    skills = skills
        .map(
          (CustomizeSkill row) =>
              row.id == skill.id ? row.copyWith(enabled: enabled) : row,
        )
        .toList();
  }

  CustomizeSkill? _parseSkill(dynamic raw) {
    final Map<String, dynamic> row = _map(raw);
    final String? name = _string(row['name']);
    if (name == null) return null;
    final Map<String, dynamic> iface = _map(row['interface']);
    final String? path = _string(row['path']);
    final String scope = _string(row['scope']) ?? 'unknown';
    return CustomizeSkill(
      id: path ?? '$scope:$name',
      name: name,
      description: _string(row['description']) ?? '',
      displayName: _string(iface['displayName']),
      path: _normalizePath(path),
      scope: scope,
      enabled: row['enabled'] is bool ? row['enabled'] as bool : true,
    );
  }

  List<CustomizePlugin> _parsePluginMarketplaces(Object? raw) {
    final List<CustomizePlugin> result = <CustomizePlugin>[];
    final Map<String, dynamic> root = _map(raw);
    for (final dynamic marketRaw in _list(root['marketplaces'])) {
      final Map<String, dynamic> market = _map(marketRaw);
      final String marketName = _string(market['name']) ?? '';
      final String? marketPath = _string(market['path']);
      final String? marketDisplay = _string(
        _map(market['interface'])['displayName'],
      );
      for (final dynamic pluginRaw in _list(market['plugins'])) {
        final CustomizePlugin? plugin = _parsePlugin(
          pluginRaw,
          marketplaceName: marketName,
          marketplacePath: marketPath,
          marketplaceDisplay: marketDisplay,
        );
        if (plugin != null) result.add(plugin);
      }
    }
    return _dedupePlugins(result);
  }

  CustomizePlugin? _parsePlugin(
    dynamic raw, {
    String marketplaceName = '',
    String? marketplacePath,
    String? marketplaceDisplay,
  }) {
    final Map<String, dynamic> row = _map(raw);
    final String? name = _string(row['name']);
    if (name == null) return null;
    final Map<String, dynamic> iface = _map(row['interface']);
    return CustomizePlugin(
      id:
          _string(row['id']) ??
          (marketplaceName.isNotEmpty ? '$name@$marketplaceName' : name),
      name: name,
      marketplaceName: marketplaceName,
      marketplacePath: marketplacePath,
      displayName: _string(iface['displayName']) ?? marketplaceDisplay,
      description:
          _string(iface['shortDescription']) ??
          _string(iface['longDescription']),
      remotePluginId: _string(row['remotePluginId']),
      installed: row['installed'] is bool && row['installed'] as bool,
      enabled: row['enabled'] is bool && row['enabled'] as bool,
      availability: _string(row['availability']),
      installPolicy: _string(row['installPolicy']),
    );
  }

  List<CustomizeSkill> _dedupeSkills(List<CustomizeSkill> rows) {
    final Map<String, CustomizeSkill> unique = <String, CustomizeSkill>{};
    for (final CustomizeSkill row in rows) {
      unique.putIfAbsent(row.id, () => row);
    }
    return unique.values.toList();
  }

  List<CustomizePlugin> _dedupePlugins(List<CustomizePlugin> rows) {
    final Map<String, CustomizePlugin> unique = <String, CustomizePlugin>{};
    for (final CustomizePlugin row in rows) {
      unique.putIfAbsent(row.identity, () => row);
    }
    return unique.values.toList();
  }

  List<CustomizeSkill> _readSkillsFromDisk() {
    const List<String> roots = <String>[
      '/root/.codex/skills/.system',
      '/root/.codex/skills',
      '/root/.agents/skills',
      '/root/workspace/.codex/skills',
      '/root/workspace/.agents/skills',
    ];
    final Map<String, CustomizeSkill> found = <String, CustomizeSkill>{};
    for (final String rootPath in roots) {
      final Directory hostRoot = Directory(
        '${rootfs.path}/${rootPath.substring(1)}',
      );
      if (!hostRoot.existsSync()) continue;
      try {
        for (final FileSystemEntity entity in hostRoot.listSync(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is! File || entity.uri.pathSegments.last != 'SKILL.md') {
            continue;
          }
          final String guestPath =
              '/${entity.path.substring(rootfs.path.length + 1)}';
          final String text = entity.readAsStringSync();
          final String? name = _frontmatter(text, 'name');
          final String? description = _frontmatter(text, 'description');
          final String folder = entity.parent.path
              .split(Platform.pathSeparator)
              .last;
          final String scope = rootPath.contains('/.system/')
              ? 'system'
              : rootPath.startsWith('/root/workspace/')
              ? 'repo'
              : 'user';
          found.putIfAbsent(
            guestPath,
            () => CustomizeSkill(
              id: guestPath,
              name: name ?? folder,
              description: description ?? '',
              scope: scope,
              path: guestPath,
              enabled: name != null,
              fromDisk: true,
            ),
          );
        }
      } on FileSystemException {
        // A broken entry should not hide valid skills in other roots.
      }
    }
    return found.values.toList();
  }

  String? _frontmatter(String content, String key) {
    if (!content.startsWith('---')) return null;
    bool inFrontmatter = false;
    for (final String line in const LineSplitter().convert(content)) {
      if (line.trim() == '---') {
        if (inFrontmatter) break;
        inFrontmatter = true;
        continue;
      }
      if (!inFrontmatter) continue;
      final RegExpMatch? match = RegExp('^${RegExp.escape(key)}:\\s*(.*)')
          .firstMatch(line);
      if (match != null) {
        final String value = match.group(1)?.trim() ?? '';
        return value.replaceAll('\"', '').replaceAll("'", '');
      }
    }
    return null;
  }

  String? _normalizePath(String? raw) {
    if (raw == null) return null;
    if (!raw.startsWith('file:')) return raw;
    final String path = raw.replaceFirst(RegExp(r'^file:(//)?'), '');
    return path.startsWith('/') ? Uri.decodeComponent(path) : raw;
  }

  Map<String, dynamic> _map(dynamic value) =>
      value is Map<String, dynamic> ? value : <String, dynamic>{};
  List<dynamic> _list(dynamic value) =>
      value is List<dynamic> ? value : const [];
  String? _string(dynamic value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;
}
