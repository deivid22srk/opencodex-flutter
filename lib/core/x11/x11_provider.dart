/// Riverpod controller tying the X11 server, the VNC client and the UI together.
///
/// Lives in `core/x11` (not `application/providers.dart`) so the feature is
/// self-contained and cannot conflict with unrelated edits in main.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../runtime/rootfs_installer.dart';
import '../runtime/runtime_manager.dart';
import '../runtime/gpu_acceleration.dart';
import 'rfb_client.dart';
import 'rfb_protocol.dart';
import 'x11_server.dart';

/// Snapshot rendered by the X11 screen.
class X11State {
  const X11State({
    this.serverState = X11ServerState.stopped,
    this.packagesReady = false,
    this.installing = false,
    this.serverLogs = const <String>[],
    this.vnc = const VncConnectionState(VncStatus.disconnected),
    this.framebuffer,
    this.host = '127.0.0.1',
    this.port = 5900,
    this.error,
    this.gpu = const GpuStatus(),
    this.probingGpu = false,
  });

  final X11ServerState serverState;
  final bool packagesReady;
  final bool installing;
  final List<String> serverLogs;
  final VncConnectionState vnc;
  final RfbFramebuffer? framebuffer;
  final String host;
  final int port;
  final String? error;

  /// Latest GPU probe (Turnip/Zink). `GpuStatus()` means "not probed yet".
  final GpuStatus gpu;
  final bool probingGpu;

  bool get serverRunning => serverState == X11ServerState.running;

  X11State copyWith({
    X11ServerState? serverState,
    bool? packagesReady,
    bool? installing,
    List<String>? serverLogs,
    VncConnectionState? vnc,
    RfbFramebuffer? framebuffer,
    bool clearFramebuffer = false,
    String? host,
    int? port,
    String? error,
    bool clearError = false,
    GpuStatus? gpu,
    bool? probingGpu,
  }) {
    return X11State(
      serverState: serverState ?? this.serverState,
      packagesReady: packagesReady ?? this.packagesReady,
      installing: installing ?? this.installing,
      serverLogs: serverLogs ?? this.serverLogs,
      vnc: vnc ?? this.vnc,
      framebuffer: clearFramebuffer ? null : (framebuffer ?? this.framebuffer),
      host: host ?? this.host,
      port: port ?? this.port,
      error: clearError ? null : (error ?? this.error),
      gpu: gpu ?? this.gpu,
      probingGpu: probingGpu ?? this.probingGpu,
    );
  }
}

class X11Controller extends AsyncNotifier<X11State> {
  X11ServerController? _server;
  VncClient? _client;
  StreamSubscription<String>? _logSub;
  StreamSubscription<X11ServerState>? _serverStateSub;
  StreamSubscription<RfbFramebuffer>? _frameSub;
  StreamSubscription<VncConnectionState>? _vncSub;
  bool _subscribed = false;

  @override
  Future<X11State> build() async {
    final Directory base = await resolveRuntimeBaseDir();
    final X11ServerController server = X11ServerController(base);
    _server = server;
    ref.onDispose(() {
      _logSub?.cancel();
      _serverStateSub?.cancel();
      _frameSub?.cancel();
      _vncSub?.cancel();
      _client?.dispose();
      _client = null;
      unawaited(server.stop());
      server.dispose();
    });
    final RootfsInstaller installer = RootfsInstaller(base);
    return X11State(
      packagesReady: X11Packages(installer.rootfs).isReady,
      gpu: GpuStatus(deviceNode: hostHasKgsl()),
    );
  }

  X11State get _current => state.value ?? const X11State();

  void _update(X11State next) {
    if (!state.hasValue) return;
    state = AsyncData(next);
  }

  /// Subscribes once the notifier has a value (subscriptions in [build] would
  /// race the initial AsyncData assignment).
  void _ensureSubscriptions() {
    if (_subscribed) return;
    final X11ServerController? server = _server;
    if (server == null) return;
    _subscribed = true;
    _logSub = server.logs.listen((String line) {
      final List<String> logs = <String>[..._current.serverLogs, line];
      while (logs.length > 200) {
        logs.removeAt(0);
      }
      _update(_current.copyWith(serverLogs: logs));
    });
    _serverStateSub = server.states.listen((X11ServerState state) {
      _update(_current.copyWith(serverState: state));
    });
  }

  void clearError() => _update(_current.copyWith(clearError: true));

  void setEndpoint({required String host, required int port}) {
    _update(
      _current.copyWith(
        host: host.trim().isEmpty ? '127.0.0.1' : host.trim(),
        port: port,
      ),
    );
  }

  X11ServerController get server {
    final X11ServerController? controller = _server;
    if (controller == null) {
      throw StateError('Controlador X11 ainda não inicializado');
    }
    return controller;
  }

  Future<void> refreshPackages() async {
    final X11ServerController controller = server;
    _update(_current.copyWith(packagesReady: controller.packages().isReady));
  }

  Future<void> installPackages() async {
    final X11ServerController controller = server;
    _ensureSubscriptions();
    _update(
      _current.copyWith(
        installing: true,
        clearError: true,
        serverLogs: const <String>[],
      ),
    );
    try {
      await controller.installPackages();
      await refreshPackages();
      _update(_current.copyWith(installing: false));
    } catch (error) {
      _update(
        _current.copyWith(
          installing: false,
          error: 'Instalação dos pacotes falhou: $error',
        ),
      );
    }
  }

  Future<void> startServer() async {
    final X11ServerController controller = server;
    _ensureSubscriptions();
    _update(_current.copyWith(clearError: true));
    try {
      await controller.start();
      _update(
        _current.copyWith(
          serverState: X11ServerState.running,
          packagesReady: true,
        ),
      );
      // Auto-detect the GPU stack once the desktop is up, so the user sees
      // whether they got hardware Turnip or software rendering.
      unawaited(probeGpu());
    } catch (error) {
      _update(
        _current.copyWith(serverState: X11ServerState.failed, error: '$error'),
      );
    }
  }

  /// Runs the Turnip/Zink diagnostics inside the guest and stores the result.
  Future<void> probeGpu() async {
    final X11ServerController controller = server;
    _update(_current.copyWith(probingGpu: true));
    final GpuStatus status = await controller.probeGpu();
    _update(_current.copyWith(gpu: status, probingGpu: false));
  }

  Future<void> stopServer() async {
    final X11ServerController controller = server;
    await controller.stop();
    _update(_current.copyWith(serverState: X11ServerState.stopped));
  }

  Future<void> connect() async {
    final X11State current = _current;
    final VncClient client = VncClient(host: current.host, port: current.port);
    _client?.dispose();
    _client = client;
    _frameSub?.cancel();
    _vncSub?.cancel();
    _frameSub = client.frames.listen((RfbFramebuffer frame) {
      _update(
        _current.copyWith(
          framebuffer: frame,
          vnc: const VncConnectionState(VncStatus.connected),
        ),
      );
    });
    _vncSub = client.states.listen((VncConnectionState state) {
      _update(_current.copyWith(vnc: state));
    });
    _update(
      _current.copyWith(
        clearFramebuffer: true,
        clearError: true,
        vnc: const VncConnectionState(VncStatus.connecting),
      ),
    );
    try {
      await client.connect();
    } catch (error) {
      _update(
        _current.copyWith(
          vnc: VncConnectionState(VncStatus.failed, '$error'),
          error: 'Conexão VNC falhou: $error',
        ),
      );
    }
  }

  Future<void> disconnect() async {
    _client?.dispose();
    _client = null;
    await _frameSub?.cancel();
    await _vncSub?.cancel();
    _frameSub = null;
    _vncSub = null;
    _update(
      _current.copyWith(
        clearFramebuffer: true,
        vnc: const VncConnectionState(VncStatus.disconnected),
      ),
    );
  }

  void sendPointer({required int x, required int y, required int mask}) {
    _client?.sendPointer(x: x, y: y, buttonMask: mask);
  }

  void sendText(String text) {
    final VncClient? client = _client;
    if (client == null) return;
    for (final int rune in text.runes) {
      final String character = String.fromCharCode(rune);
      client.sendKey(keysymForCharacter(character));
    }
  }

  void sendSpecialKey(int keysym) {
    _client?.sendKey(keysym);
  }
}

final AsyncNotifierProvider<X11Controller, X11State> x11Provider =
    AsyncNotifierProvider<X11Controller, X11State>(X11Controller.new);
