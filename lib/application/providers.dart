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
import '../core/codex/native_transport.dart';
import '../core/codex/process_transport.dart';
import '../core/codex/wire_types.dart';
import '../core/config/app_settings.dart';
import '../core/config/exec_env.dart';
import '../core/config/mcp_client.dart';
import '../core/runtime/downloader.dart';
import '../core/runtime/foreground_service.dart';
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
  // OPENCODEX: transporte vivo (nativo in-process ou proot fallback).
  ProcessTransport? _transport;
  CodexClient? _client;
  StreamSubscription<String>? _logSub;
  StreamSubscription<int>? _exitSub;
  StreamSubscription<UiEvent>? _eventSub;
  final StreamController<UiEvent> _events =
      StreamController<UiEvent>.broadcast();

  CodexClient? get client => _client;

  /// Global stream of app-server UiEvents (login, approvals, turns…).
  /// Independent of screens: session, account and notifications subscribe here.
  Stream<UiEvent> get events => _events.stream;

  @override
  Future<RuntimeState> build() async {
    ref.onDispose(() {
      _logSub?.cancel();
      _exitSub?.cancel();
      _eventSub?.cancel();
      _events.close();
    });
    final Directory base = await resolveRuntimeBaseDir();
    final RootfsInstaller installer = RootfsInstaller(base);
    // Self-heal installs produced by broken releases (binary left at the
    // tarball's target-triple path instead of /usr/local/bin/codex). The
    // adoption is pure file juggling, so it always runs and costs nothing.
    try {
      await installer.repairFromBrokenLayout();
    } catch (_) {
      // Never block startup on the heal; a later explicit install/repair
      // will retry.
    }
    // Self-heal installs made before the extraction fix: the absolute
    // symlinks (TLS certs, /var/run, ssl dirs) were dropped by the old
    // extractor, which breaks HTTPS from inside the rootfs. Cheap,
    // idempotent, no re-download.
    try {
      // First: installs produced by the broken package:archive extraction
      // have NO executable files in the rootfs (proot: '/usr/bin/env' is not
      // executable). Re-extract from the cached archive — no re-download.
      if (installer.needsPermissionFix) {
        await installer.healPermissionsFromCache();
      }
      if (installer.rootfs.existsSync() && installer.hasDroppedSymlinks) {
        await installer.healDroppedSymlinks();
      }
    } catch (_) {
      // Never block startup on the heal; a later explicit install/repair
      // will retry.
    }
    if (installer.isInstalled) {
      return RuntimeState(status: const RuntimeReady());
    }
    return RuntimeState(status: const RuntimeNotInstalled());
  }

  /// Installs the runtime, emitting monotonic progress. The Android
  /// foreground service keeps the process alive during the (potentially
  /// long) downloads. Returns whether the environment is usable afterwards.
  Future<bool> install() async {
    final Directory base = await resolveRuntimeBaseDir();
    final RootfsInstaller installer = RootfsInstaller(base);
    final List<String> logs = state.value?.logs ?? <String>[];
    state = AsyncData(
      RuntimeState(
        status: const RuntimeInstalling(fraction: 0, stepLabel: 'iniciando…'),
        logs: logs,
      ),
    );
    await RuntimeForegroundService.start();
    try {
      await installer.install(
        cancelToken: null,
        onProgress: (InstallProgress p) {
          final double f = p.fraction.clamp(0.0, 1.0);
          final String detail = p.detail == null ? '' : ' · ${p.detail}';
          state = AsyncData(
            RuntimeState(
              status: RuntimeInstalling(
                fraction: f,
                stepLabel:
                    'Etapa ${p.stepIndex}/${p.stepCount} — ${p.step.label}$detail',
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
      return installer.isInstalled;
    } catch (e) {
      final List<String> messages = <String>[
        'Falha na instalação: $e',
        if (e is Sha256MismatchException || e is IncompleteDownloadException)
          'O download será retomado do ponto válido na próxima tentativa.'
        else
          'Verifique a conexão e tente novamente.',
      ];
      state = AsyncData(
        RuntimeState(
          status: RuntimeError(messages.join('\n')),
          logs: state.value?.logs ?? logs,
        ),
      );
      return false;
    } finally {
      await RuntimeForegroundService.stop();
    }
  }

  /// Starts the runtime + codex client handshake. Returns the client.
  Future<CodexClient?> start() async {
    final RuntimeState current = state.value ?? const RuntimeState();
    if (current.status is RuntimeRunning && _client != null) return _client;

    // Heal a broken-layout install before the transport check rejects the
    // start with "Ambiente não instalado" (login flows through here).
    final Directory base = await resolveRuntimeBaseDir();
    final RootfsInstaller healer = RootfsInstaller(base);
    try {
      await healer.repairFromBrokenLayout();
      // Same startup self-heal as RuntimeManager.kt: installs created before
      // the code-mode host existed would fail every shell command.
      if (healer.isInstalled && !healer.codeModeHostBinary.existsSync()) {
        await healer.repairCodeModeHost();
      }
      // Restore the symlink layer dropped by pre-fix extractions (cheap,
      // idempotent, no re-download) so TLS works before the child starts.
      if (healer.rootfs.existsSync() && healer.hasDroppedSymlinks) {
        await healer.healDroppedSymlinks();
      }
    } catch (_) {}

    // Auto-install: tapping "Entrar com ChatGPT" (or any flow that starts the
    // runtime) must never dead-end in an error when the environment is
    // simply missing — run the install pipeline (progress shows on the
    // Ambiente screen) and continue once it is ready. A rootfs without the
    // perms marker is the broken-extraction install: the same pipeline heals
    // it (cache hit → no re-download) before proot is spawned.
    if (!healer.isInstalled || healer.needsPermissionFix) {
      final bool ok = await install();
      if (!ok || !healer.isInstalled || healer.needsPermissionFix) {
        throw StateError(
          'Ambiente não instalado — rode a instalação na tela Ambiente',
        );
      }
    }

    final AppSettings settings = ref.read(settingsProvider);
    if (settings.githubToken != null && settings.githubToken!.isNotEmpty) {
      await _ensureGitInstalled(base, healer);
    }
    // OPENCODEX: caminho principal = Codex nativo in-process (FFI, sem
    // processo/stdio — ADR-005). O transporte proot (binário externo +
    // JSONL por pipes) permanece só como fallback quando a .so não está
    // empacotada no binário; será removido na fase 6 (paridade alcançada).
    ProcessTransport transport;
    String transportLabel;
    if (NativeTransport.isAvailable()) {
      final NativeTransport native = await NativeTransport.create(
        providerKey: settings.externalProviderKey,
        githubToken: settings.githubToken,
      );
      transport = native;
      transportLabel = 'codex nativo (in-process)';
      await _logSub?.cancel();
      _logSub = native.logs.listen((String line) {
        final List<String> logs = <String>[
          ...(state.value?.logs ?? <String>[]),
          line,
        ];
        if (logs.length > 500) logs.removeRange(0, logs.length - 500);
        final RuntimeState? s = state.value;
        if (s != null) state = AsyncData(s.copyWith(logs: logs));
      });
    } else {
      final ProotTransport proot = ProotTransport(
        base,
        childEnvironment: defaultChildEnvironment(
          providerKey: settings.externalProviderKey,
          githubToken: settings.githubToken,
        ),
      );
      transport = proot;
      transportLabel = 'codex em proot (fallback)';
      await _logSub?.cancel();
      _logSub = proot.logs.listen((String line) {
        final List<String> logs = <String>[
          ...(state.value?.logs ?? <String>[]),
          line,
        ];
        if (logs.length > 500) logs.removeRange(0, logs.length - 500);
        final RuntimeState? s = state.value;
        if (s != null) state = AsyncData(s.copyWith(logs: logs));
      });
    }
    await _exitSub?.cancel();
    _exitSub = transport.exited.listen((int code) {
      final RuntimeState? s = state.value;
      if (s != null) {
        // exitSummary carries the exit code + the stderr tail (e.g. proot's
        // "can't create temporary directory"), so the Ambiente screen shows
        // the real cause instead of a bare code.
        final String summary = transport.exitSummary ?? 'código $code';
        state = AsyncData(
          s.copyWith(status: RuntimeError('Runtime encerrado — $summary')),
        );
      }
      _eventSub?.cancel();
      _eventSub = null;
      RuntimeForegroundService.stop();
    });

    await RuntimeForegroundService.start();
    await transport.start();
    final CodexClient client = CodexClient(transport);
    await client.connect();
    _transport = transport is ProotTransport ? transport : null;
    _client = client;
    await _eventSub?.cancel();
    _eventSub = client.events.listen(_events.add, cancelOnError: false);
    state = AsyncData(
      (state.value ?? const RuntimeState(status: RuntimeReady())).copyWith(
        status: const RuntimeRunning(),
      ),
    );
    _logs.add('runtime ativo: $transportLabel');
    return client;
  }

  Future<void> _ensureGitInstalled(
    Directory base,
    RootfsInstaller installer,
  ) async {
    if (File('${installer.rootfs.path}/usr/bin/git').existsSync()) return;

    final File proot = installer.prootBinary;
    if (!proot.existsSync() || !installer.prootLoader.existsSync()) {
      throw StateError('PRoot não encontrado para instalar o Git.');
    }
    final Directory prootTmp = Directory('${base.path}/proot-tmp');
    if (!prootTmp.existsSync()) await prootTmp.create(recursive: true);
    final List<String> command = <String>[
      proot.path,
      '--kill-on-exit',
      '--link2symlink',
      '-0',
      '-r',
      installer.rootfs.path,
      '-b',
      '/dev',
      '-b',
      '/proc',
      '-b',
      '/sys',
      '-w',
      '/root/workspace',
      '/usr/bin/env',
      '-i',
      'HOME=/root',
      'PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
      'LANG=C.UTF-8',
      'DEBIAN_FRONTEND=noninteractive',
      '/bin/sh',
      '-c',
      'apt-get update && apt-get install -y --no-install-recommends git',
    ];
    void appendLog(String line) {
      final RuntimeState? current = state.value;
      if (current == null || line.trim().isEmpty) return;
      final List<String> logs = <String>[...current.logs, line.trim()];
      if (logs.length > 500) logs.removeRange(0, logs.length - 500);
      state = AsyncData(current.copyWith(logs: logs));
    }

    appendLog('GitHub: instalando Git no ambiente Debian…');
    await RuntimeForegroundService.start();
    try {
      final Process process = await Process.start(
        command.first,
        command.sublist(1),
        workingDirectory: base.path,
        environment: <String, String>{
          'PROOT_LOADER': installer.prootLoader.path,
          'PROOT_TMP_DIR': prootTmp.path,
          'PROOT_NO_SECCOMP': '1',
        },
        runInShell: false,
      );
      final Future<void> stdout = process.stdout
          .transform(const Utf8Decoder())
          .transform(const LineSplitter())
          .forEach(appendLog);
      final Future<void> stderr = process.stderr
          .transform(const Utf8Decoder())
          .transform(const LineSplitter())
          .forEach(appendLog);
      final int code = await process.exitCode;
      await Future.wait<void>(<Future<void>>[stdout, stderr]);
      if (code != 0 ||
          !File('${installer.rootfs.path}/usr/bin/git').existsSync()) {
        throw StateError('Instalação do Git falhou (código $code).');
      }
      appendLog('Git instalado; autenticação HTTPS usa o token do ambiente.');
    } finally {
      await RuntimeForegroundService.stop();
    }
  }

  Future<void> stop() async {
    await _eventSub?.cancel();
    _eventSub = null;
    await _client?.dispose();
    _client = null;
    await _transport?.stop();
    _transport = null;
    await RuntimeForegroundService.stop();
    state = AsyncData(
      (state.value ?? const RuntimeState()).copyWith(
        status: const RuntimeReady(),
      ),
    );
  }
}

final AsyncNotifierProvider<RuntimeController, RuntimeState> runtimeProvider =
    AsyncNotifierProvider<RuntimeController, RuntimeState>(
      RuntimeController.new,
    );

// ---------------------------------------------------------------------------
// Account (ChatGPT device-code login / API key) — mirrors LoginScreen.kt flow
// ---------------------------------------------------------------------------

/// Pending device-code login shown on the login card (code + verification URL).
class DeviceLoginUi {
  const DeviceLoginUi({required this.loginId, required this.url, this.code});
  final String loginId;
  final String url;
  final String? code;
}

class AccountUiState {
  const AccountUiState({
    this.busy = false,
    this.pendingLogin,
    this.account,
    this.lastError,
    this.loggedIn = false,
  });
  final bool busy;

  /// Non-null while waiting for the user to authorize (device code card).
  final DeviceLoginUi? pendingLogin;
  final AccountState? account;
  final String? lastError;
  final bool loggedIn;

  AccountUiState copyWith({
    bool? busy,
    DeviceLoginUi? pendingLogin,
    bool clearPendingLogin = false,
    AccountState? account,
    String? lastError,
    bool clearError = false,
    bool? loggedIn,
  }) {
    return AccountUiState(
      busy: busy ?? this.busy,
      pendingLogin: clearPendingLogin
          ? null
          : (pendingLogin ?? this.pendingLogin),
      account: account ?? this.account,
      lastError: clearError ? null : (lastError ?? this.lastError),
      loggedIn: loggedIn ?? this.loggedIn,
    );
  }
}

class AccountController extends Notifier<AccountUiState> {
  StreamSubscription<UiEvent>? _sub;

  @override
  AccountUiState build() {
    ref.onDispose(() => _sub?.cancel());
    _sub = ref.watch(runtimeProvider.notifier).events.listen(_onEvent);
    return const AccountUiState();
  }

  Future<CodexClient?> _client() async {
    final RuntimeController runtime = ref.read(runtimeProvider.notifier);
    return runtime.start();
  }

  /// Primary path: ChatGPT device-code login (browser fallback handled by
  /// the client, same as CodexClient.kt).
  Future<void> startChatgptLogin() async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final CodexClient? client = await _client();
      if (client == null) {
        state = state.copyWith(
          busy: false,
          lastError: 'Runtime indisponível — instale o ambiente primeiro',
        );
        return;
      }
      final DeviceLogin login = await client.startChatgptLogin();
      state = state.copyWith(
        busy: false,
        pendingLogin: DeviceLoginUi(
          loginId: login.loginId,
          url: login.url,
          code: login.code,
        ),
      );
    } catch (e) {
      state = state.copyWith(busy: false, lastError: 'Login falhou: $e');
    }
  }

  Future<void> loginWithApiKey(String key) async {
    final String trimmed = key.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(lastError: 'Chave de API vazia');
      return;
    }
    state = state.copyWith(busy: true, clearError: true);
    try {
      final CodexClient? client = await _client();
      if (client == null) {
        state = state.copyWith(
          busy: false,
          lastError: 'Runtime indisponível — instale o ambiente primeiro',
        );
        return;
      }
      await client.loginWithApiKey(trimmed);
      await refreshAccount();
      state = state.copyWith(busy: false, loggedIn: true, clearError: true);
    } catch (e) {
      state = state.copyWith(busy: false, lastError: 'Login falhou: $e');
    }
  }

  Future<void> cancelPendingLogin() async {
    final DeviceLoginUi? pending = state.pendingLogin;
    if (pending == null) return;
    try {
      final CodexClient? client = await _client();
      if (client != null) await client.cancelLogin(pending.loginId);
    } catch (_) {}
    state = state.copyWith(clearPendingLogin: true);
  }

  Future<void> logout() async {
    try {
      final CodexClient? client = await _client();
      if (client != null) await client.logout();
    } catch (_) {}
    state = const AccountUiState();
  }

  Future<void> refreshAccount() async {
    try {
      final CodexClient? client = await _client();
      if (client == null) return;
      final AccountState info = await client.account();
      state = state.copyWith(
        account: info,
        loggedIn: info.type != null && info.type!.isNotEmpty,
        clearError: true,
      );
    } catch (_) {
      // Not logged in / runtime down: leave state as-is.
    }
  }

  void _onEvent(UiEvent event) {
    if (event is LoginCompletedEvent) {
      if (event.success) {
        state = state.copyWith(
          clearPendingLogin: true,
          busy: false,
          loggedIn: true,
          clearError: true,
        );
        refreshAccount();
      } else {
        state = state.copyWith(
          clearPendingLogin: true,
          busy: false,
          lastError: 'Login falhou: ${event.error ?? 'erro'}',
        );
      }
    } else if (event is AccountUpdatedEvent) {
      refreshAccount();
    }
  }
}

final NotifierProvider<AccountController, AccountUiState> accountProvider =
    NotifierProvider<AccountController, AccountUiState>(AccountController.new);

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
// Experimental features (CLI `codex features list`)
// ---------------------------------------------------------------------------

class FeaturesState {
  const FeaturesState({
    this.features = const <ExperimentalFeature>[],
    this.busy = false,
    this.error,
  });
  final List<ExperimentalFeature> features;
  final bool busy;
  final String? error;
}

class FeaturesController extends AsyncNotifier<FeaturesState> {
  @override
  Future<FeaturesState> build() async => const FeaturesState();

  Future<void> load() async {
    final RuntimeController runtime = ref.read(runtimeProvider.notifier);
    final CodexClient? client = runtime.client;
    if (client == null || !client.connected) {
      state = const AsyncData(
        FeaturesState(error: 'Ligue o ambiente para ver as features'),
      );
      return;
    }
    state = const AsyncData(FeaturesState(busy: true));
    try {
      final List<ExperimentalFeature> features = await client.listFeatures();
      features.sort(
        (ExperimentalFeature a, ExperimentalFeature b) =>
            a.name.compareTo(b.name),
      );
      state = AsyncData(FeaturesState(features: features));
    } catch (e) {
      state = AsyncData(
        FeaturesState(error: 'experimentalFeature/list falhou: $e'),
      );
    }
  }

  Future<void> toggle(String name, bool enabled) async {
    final CodexClient? client = ref.read(runtimeProvider.notifier).client;
    if (client == null) return;
    final FeaturesState current = state.value ?? const FeaturesState();
    // Optimistic update.
    final List<ExperimentalFeature> next = current.features.map((
      ExperimentalFeature f,
    ) {
      if (f.name == name) f.enabled = enabled;
      return f;
    }).toList();
    state = AsyncData(FeaturesState(features: next));
    try {
      await client.setFeatureEnabled(name, enabled);
    } catch (e) {
      state = AsyncData(
        FeaturesState(
          features: current.features,
          error: 'Falha ao alternar $name: $e',
        ),
      );
    }
  }
}

final AsyncNotifierProvider<FeaturesController, FeaturesState>
featuresProvider = AsyncNotifierProvider<FeaturesController, FeaturesState>(
  FeaturesController.new,
);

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
