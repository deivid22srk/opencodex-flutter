/// Application layer providers (Riverpod). Manual DI mirroring the original
/// `AppContainer`: settings, runtime, session, MCP, venv and GitHub.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/codex/codex_client.dart';
import '../core/config/app_settings.dart';
import '../core/config/exec_env.dart';
import '../core/config/mcp_client.dart';
import '../core/runtime/rootfs_installer.dart';
import '../core/runtime/runtime_manager.dart';
import '../design_system/oc_palette.dart';
import '../design_system/theme.dart';
import 'session_controller.dart';

/// Prepared in main() and overridden on [ProviderScope].
final Provider<SharedPreferences> prefsProvider = Provider<SharedPreferences>((
  ref,
) {
  throw UnimplementedError('override in ProviderScope');
});

final StateProvider<AppSettings> settingsProvider = StateProvider<AppSettings>((
  ref,
) {
  return AppSettings(); // replaced by main() after load
});

// ---------------------------------------------------------------------------
// Runtime (proot + rootfs + codex binary)
// ---------------------------------------------------------------------------

sealed class RuntimeStatus {
  const RuntimeStatus();
}

class RuntimeNotInstalled extends RuntimeStatus {
  const RuntimeNotInstalled();
}

class RuntimeInstalling extends RuntimeStatus {
  const RuntimeInstalling({required this.fraction, required this.stepLabel});
  final double fraction;
  final String stepLabel;
}

class RuntimeReady extends RuntimeStatus {
  const RuntimeReady();
}

class RuntimeRunning extends RuntimeStatus {
  const RuntimeRunning();
}

class RuntimeError extends RuntimeStatus {
  const RuntimeError(this.message);
  final String message;
}

class RuntimeState {
  const RuntimeState({
    this.status = const RuntimeNotInstalled(),
    this.logs = const <String>[],
  });
  final RuntimeStatus status;
  final List<String> logs;

  RuntimeState copyWith({RuntimeStatus? status, List<String>? logs}) =>
      RuntimeState(status: status ?? this.status, logs: logs ?? this.logs);
}

class RuntimeController extends AsyncNotifier<RuntimeState> {
  ProotTransport? _transport;
  CodexClient? _client;

  CodexClient? get client => _client;

  @override
  Future<RuntimeState> build() async {
    final Directory base = await resolveRuntimeBaseDir();
    final RootfsInstaller installer = RootfsInstaller(base);
    if (installer.isInstalled) {
      return RuntimeState(status: const RuntimeReady());
    }
    return RuntimeState(status: const RuntimeNotInstalled());
  }

  Future<void> install() async {
    final Directory base = await resolveRuntimeBaseDir();
    final RootfsInstaller installer = RootfsInstaller(base);
    final List<String> logs = state.value?.logs ?? <String>[];
    state = AsyncData(
      RuntimeState(
        status: const RuntimeInstalling(fraction: 0, stepLabel: ''),
        logs: logs,
      ),
    );
    try {
      await installer.install(
        cancelToken: null,
        onProgress: (InstallProgress p) {
          final double f = p.fraction.clamp(0.0, 1.0);
          state = AsyncData(
            RuntimeState(
              status: RuntimeInstalling(
                fraction: f,
                stepLabel:
                    '${p.step.label}${p.detail != null ? ' · ${p.detail}' : ''}',
              ),
              logs: state.value?.logs ?? logs,
            ),
          );
        },
      );
      state = AsyncData(
        RuntimeState(
          status: const RuntimeReady(),
          logs: state.value?.logs ?? logs,
        ),
      );
    } catch (e) {
      state = AsyncData(
        RuntimeState(
          status: RuntimeError('Falha na instalação: $e'),
          logs: state.value?.logs ?? logs,
        ),
      );
    }
  }

  /// Starts the runtime + codex client handshake. Returns the client.
  Future<CodexClient?> start() async {
    final RuntimeState current = state.value ?? const RuntimeState();
    final AppSettings settings = ref.read(settingsProvider);
    if (current.status is RuntimeRunning) return _client;

    final Directory base = await resolveRuntimeBaseDir();
    final ProotTransport transport = ProotTransport(
      base,
      childEnvironment: defaultChildEnvironment(
        providerKey: settings.externalProviderKey,
        githubToken: settings.githubToken,
      ),
    );
    transport.logs.listen((String line) {
      final List<String> logs = <String>[
        ...(state.value?.logs ?? <String>[]),
        line,
      ];
      if (logs.length > 500) logs.removeRange(0, logs.length - 500);
      state = AsyncData(state.value!.copyWith(logs: logs));
    });
    transport.exited.listen((int code) {
      state = AsyncData(
        state.value!.copyWith(
          status: RuntimeError('Runtime encerrado (código $code)'),
        ),
      );
    });

    await transport.start();
    final CodexClient client = CodexClient(transport);
    await client.connect();
    _transport = transport;
    _client = client;
    state = AsyncData(state.value!.copyWith(status: const RuntimeRunning()));
    return client;
  }

  Future<void> stop() async {
    await _client?.dispose();
    _client = null;
    await _transport?.stop();
    _transport = null;
    state = AsyncData(state.value!.copyWith(status: const RuntimeReady()));
  }
}

final AsyncNotifierProvider<RuntimeController, RuntimeState> runtimeProvider =
    AsyncNotifierProvider<RuntimeController, RuntimeState>(
      RuntimeController.new,
    );

// ---------------------------------------------------------------------------
// Session (chat)
// ---------------------------------------------------------------------------

final NotifierProvider<SessionController, SessionState> sessionProvider =
    NotifierProvider<SessionController, SessionState>(SessionController.new);

// ---------------------------------------------------------------------------
// MCP servers
// ---------------------------------------------------------------------------

class McpState {
  const McpState({required this.servers, required this.toolCounts});
  final List<McpServerConfig> servers;
  final Map<String, String> toolCounts; // server id -> probe status
}

class McpController extends AsyncNotifier<McpState> {
  late McpClient _client;

  @override
  Future<McpState> build() async {
    _client = McpClient();
    final Directory docs = await getApplicationSupportDirectory();
    final File file = File('${docs.path}/mcp_servers.json');
    List<McpServerConfig> servers = <McpServerConfig>[];
    if (file.existsSync()) {
      try {
        servers =
            ((await file.readAsString().then(jsonDecode)) as List<dynamic>)
                .whereType<Map<String, dynamic>>()
                .map(McpServerConfig.fromJson)
                .toList();
      } catch (_) {}
    }
    return McpState(servers: servers, toolCounts: const <String, String>{});
  }

  Future<void> _persist(List<McpServerConfig> servers) async {
    final Directory docs = await getApplicationSupportDirectory();
    final File file = File('${docs.path}/mcp_servers.json');
    await file.writeAsString(
      jsonEncode(servers.map((McpServerConfig s) => s.toJson()).toList()),
    );
    state = AsyncData(
      McpState(
        servers: servers,
        toolCounts: state.value?.toolCounts ?? const {},
      ),
    );
  }

  Future<void> addServer(String name, String url) async {
    final McpState current = state.value!;
    final McpServerConfig server = McpServerConfig(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      url: url,
    );
    final List<McpServerConfig> servers = <McpServerConfig>[
      ...current.servers,
      server,
    ];
    await _persist(servers);
  }

  Future<void> removeServer(String id) async {
    final McpState current = state.value!;
    final List<McpServerConfig> servers = current.servers
        .where((McpServerConfig s) => s.id != id)
        .toList();
    await _persist(servers);
  }

  Future<void> toggleServer(String id, bool enabled) async {
    final McpState current = state.value!;
    final List<McpServerConfig> servers = <McpServerConfig>[];
    for (final McpServerConfig s in current.servers) {
      if (s.id == id) s.enabled = enabled;
      servers.add(s);
    }
    await _persist(servers);
  }

  Future<void> probeServer(String id) async {
    final McpState current = state.value!;
    final McpServerConfig? server = current.servers
        .where((McpServerConfig s) => s.id == id)
        .firstOrNull;
    if (server == null) return;
    final Map<String, String> counts = <String, String>{...current.toolCounts};
    counts[id] = 'verificando…';
    state = AsyncData(McpState(servers: current.servers, toolCounts: counts));
    final String status = await _client.probe(server);
    counts[id] = status;
    state = AsyncData(McpState(servers: current.servers, toolCounts: counts));
  }
}

final AsyncNotifierProvider<McpController, McpState> mcpProvider =
    AsyncNotifierProvider<McpController, McpState>(McpController.new);

// ---------------------------------------------------------------------------
// Execution environments (virtual envs)
// ---------------------------------------------------------------------------

class VenvState {
  const VenvState({
    required this.environments,
    this.activeId,
    this.selectedLog = const <String>[],
  });
  final List<ExecEnvironment> environments;
  final String? activeId;
  final List<String> selectedLog;
}

class VenvController extends AsyncNotifier<VenvState> {
  late ExecEnvManager _manager;

  @override
  Future<VenvState> build() async {
    _manager = await _openManager();
    await _manager.load();
    final String? activeId = _manager.environments
        .where((ExecEnvironment e) => e.active)
        .firstOrNull
        ?.id;
    return VenvState(
      environments: List<ExecEnvironment>.from(_manager.environments),
      activeId: activeId,
      selectedLog: _manager.environments.firstOrNull?.log ?? const <String>[],
    );
  }

  Future<ExecEnvManager> _openManager() async {
    final Directory docs = await getApplicationSupportDirectory();
    final File file = File('${docs.path}/exec_envs.json');
    final ExecEnvManager manager = ExecEnvManager(file);
    return manager;
  }

  Future<void> refresh() async {
    await _manager.load();
    final String? activeId = _manager.environments
        .where((ExecEnvironment e) => e.active)
        .firstOrNull
        ?.id;
    state = AsyncData(
      VenvState(
        environments: List<ExecEnvironment>.from(_manager.environments),
        activeId: activeId,
        selectedLog: state.value?.selectedLog ?? const <String>[],
      ),
    );
  }

  Future<void> create(String name) async {
    await _manager.create(name);
    await refresh();
  }

  Future<void> setActive(String? id) async {
    await _manager.setActive(id);
    await refresh();
  }

  Future<void> remove(String id) async {
    await _manager.remove(id);
    await refresh();
  }

  Future<void> select(String id) async {
    final ExecEnvironment? env = _manager.environments
        .where((ExecEnvironment e) => e.id == id)
        .firstOrNull;
    state = AsyncData(
      VenvState(
        environments: state.value!.environments,
        activeId: state.value!.activeId,
        selectedLog: env?.log ?? const <String>[],
      ),
    );
  }
}

final AsyncNotifierProvider<VenvController, VenvState> venvProvider =
    AsyncNotifierProvider<VenvController, VenvState>(VenvController.new);

// ---------------------------------------------------------------------------
// Derived appearance
// ---------------------------------------------------------------------------

final Provider<OcColors> ocColorsProvider = Provider<OcColors>((ref) {
  final AppSettings s = ref.watch(settingsProvider);
  final OcColors base = switch (s.themeMode) {
    OcThemeMode.dark => ocDarkColors,
    OcThemeMode.light => ocLightColors,
    OcThemeMode.amoled => ocAmoledColors,
    OcThemeMode.system => ocDarkColors, // resolved in app.dart by platform
  };
  final (String, Color) accent = ocAccentChoices.firstWhere(
    ((String, Color) e) => e.$1 == s.accentKey,
    orElse: () => ocAccentChoices.first,
  );
  return ocWithAccent(base, accent.$2);
});
