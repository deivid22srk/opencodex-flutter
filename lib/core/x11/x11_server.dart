/// Xvfb + x11vnc lifecycle inside the app's Debian rootfs under proot.
///
/// The desktop is a real X server (`Xvfb :99`) with a VNC server attached to
/// it. Everything runs in the same rootfs as `codex app-server`, so the agent
/// can launch GUI apps with `DISPLAY=:99`. Nothing is installed silently:
/// package installation is an explicit step with streamed output, and start()
/// fails loudly when Xvfb/x11vnc are missing.
library;

import 'dart:async';
import 'dart:io';

import '../runtime/rootfs_installer.dart';
import '../runtime/runtime_config.dart';
import '../runtime/gpu_acceleration.dart';

/// Lifecycle state of the virtual X server.
enum X11ServerState { stopped, starting, running, failed }

class X11ServerException implements Exception {
  const X11ServerException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Result of probing the rootfs for the required guest binaries.
class X11Packages {
  X11Packages(this.rootfs);

  final Directory rootfs;

  String? _first(String relative) {
    for (final String path in relative.split(' ')) {
      if (File('${rootfs.path}/$path').existsSync()) return '/$path';
    }
    return null;
  }

  String? get xvfb => _first('usr/bin/Xvfb usr/local/bin/Xvfb');
  String? get vnc => _first('usr/bin/x11vnc usr/local/bin/x11vnc');

  /// Guest path of the Turnip ICD shipped by `mesa-vulkan-drivers`.
  String? get turnipIcd => _first(
    'usr/share/vulkan/icd.d/freedreno_icd.aarch64.json '
    'usr/share/vulkan/icd.d/freedreno_icd.json',
  );

  /// Guest path of Zink (Mesa's GL-on-Vulkan driver) used for OpenGL apps.
  String? get zink => _first(
    'usr/lib/aarch64-linux-gnu/dri/zink_dri.so '
    'usr/lib/dri/zink_dri.so '
    'usr/lib/aarch64-linux-gnu/dri/swrast_dri.so',
  );

  bool get isReady => xvfb != null && vnc != null;

  /// The GPU stack is an optional enhancement: X11 works without it.
  bool get gpuReady => turnipIcd != null;

  String get missingSummary {
    final List<String> missing = <String>[];
    if (xvfb == null) missing.add('Xvfb');
    if (vnc == null) missing.add('x11vnc');
    return missing.join(' + ');
  }
}

/// Owns at most one proot process hosting Xvfb + x11vnc.
class X11ServerController {
  X11ServerController(
    this.baseDir, {
    this.display = ':99',
    this.rfbPort = 5900,
    this.width = 1280,
    this.height = 720,
  });

  final Directory baseDir;
  final String display;
  final int rfbPort;
  final int width;
  final int height;

  final StreamController<String> _logs = StreamController<String>.broadcast();
  final StreamController<X11ServerState> _states =
      StreamController<X11ServerState>.broadcast();

  Process? _process;
  X11ServerState _state = X11ServerState.stopped;
  String _logTail = '';

  Stream<String> get logs => _logs.stream;
  Stream<X11ServerState> get states => _states.stream;
  X11ServerState get state => _state;
  bool get isRunning => _process != null;
  String get logTail => _logTail;

  RootfsInstaller get installer => RootfsInstaller(baseDir);

  Directory get prootTmpDir => Directory('${baseDir.path}/proot-tmp');

  File? get prootBinary {
    final File so = installer.prootBinary;
    final File loader = installer.prootLoader;
    return so.existsSync() && loader.existsSync() ? so : null;
  }

  X11Packages packages() => X11Packages(installer.rootfs);

  void _emit(X11ServerState state) {
    _state = state;
    if (!_states.isClosed) _states.add(state);
  }

  void _log(String line) {
    if (line.trim().isEmpty) return;
    _logTail = (_logTail + line).length > 1200
        ? '${(_logTail + line).substring((_logTail + line).length - 1200)}'
        : _logTail + line;
    if (!_logs.isClosed) _logs.add(line.trim());
  }

  void _ensureProotTmpDir() {
    if (!prootTmpDir.existsSync()) prootTmpDir.createSync(recursive: true);
  }

  /// Host environment for proot itself (loader + tmp dir), mirroring
  /// `ProotTransport.prootEnv`. Contains no secrets.
  Map<String, String> get prootEnvironment => <String, String>{
    'PROOT_LOADER': installer.prootLoader.path,
    'PROOT_TMP_DIR': prootTmpDir.path,
    'PROOT_NO_SECCOMP': '1',
  };

  /// Deterministic guest environment passed to `env -i`. No tokens/keys.
  ///
  /// Includes the Turnip/Zink variables so GL/Vulkan apps launched by the agent
  /// (through `codex app-server`) reach the Adreno GPU the same way Termux
  /// does. They are harmless when the stack is missing (Mesa falls back to
  /// swrast).
  Map<String, String> get guestEnvironment => <String, String>{
    'HOME': '/root',
    'PATH': '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
    'LANG': 'C.UTF-8',
    'LC_ALL': 'C.UTF-8',
    'TERM': 'dumb',
    'TMPDIR': '/tmp',
    'SHELL': '/bin/bash',
    'USER': 'root',
    'LOGNAME': 'root',
    'DEBIAN_FRONTEND': 'noninteractive',
    'DISPLAY': display,
    ...gpuEnvironment(turnipIcd: packages().turnipIcd),
  };

  List<String> _envEntries(Map<String, String> env) => env.entries
      .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
      .toList();

  /// Shell script that starts Xvfb, then x11vnc in the foreground, keeping the
  /// X server alive and cleaning it up on exit. Pure for easy testing.
  String buildStartScript() => <String>[
    // proot rootfs images do not always contain the X socket directory.
    // Remove stale display locks left by a killed Android process first.
    'mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix',
    'rm -f /tmp/.X11-unix/X${display.replaceFirst(':', '')} '
        '/tmp/.X${display.replaceFirst(':', '')}-lock',
    'Xvfb $display -screen 0 ${width}x${height}x24 -nolisten tcp -ac &',
    'XVFB_PID=\$!',
    "trap 'kill \$XVFB_PID 2>/dev/null || true' EXIT INT TERM",
    // Wait for Xvfb's Unix socket instead of guessing how quickly it starts.
    'i=0; while [ ! -S /tmp/.X11-unix/X${display.replaceFirst(':', '')} ]; do',
    '  if ! kill -0 \$XVFB_PID 2>/dev/null; then '
        'echo \"ERRO: Xvfb encerrou durante a inicialização\"; exit 1; fi',
    '  i=\$((i + 1)); if [ \$i -ge 100 ]; then '
        'echo \"ERRO: timeout aguardando o socket X11\"; exit 1; fi',
    '  sleep 0.1',
    'done',
    'x11vnc -forever -nopw -rfbport $rfbPort -display $display -quiet -noxdamage',
  ].join('\n');

  /// Explicit apt-get script. Exposed so tests can assert it is non-silent
  /// (no `-qq`, no redirect to /dev/null) and contains no secrets.
  ///
  /// The GPU packages are the Debian equivalent of Termux' stack: its
  /// `mesa-vulkan-icd-freedreno` is Turnip, and `zink_dri.so` is the GL bridge.
  /// Termux cannot be copied into the rootfs because those libraries are built
  /// against bionic while Debian is glibc; installing Debian's Mesa puts the
  /// same drivers on the same kernel path (`/dev/kgsl-3d0`).
  String buildInstallScript() => <String>[
    'set -e',
    'export DEBIAN_FRONTEND=noninteractive',
    'apt-get update',
    'apt-get install -y --no-install-recommends xvfb x11vnc xterm',
    'apt-get install -y --no-install-recommends ${gpuPackages.join(' ')} || \\',
    '  echo "AVISO: pacotes de GPU nao instalados; segue sem aceleracao 3D"',
  ].join('\n');

  /// Exact proot argv used to start the desktop. Exposed for tests.
  List<String> buildCommand(File proot, Directory rootfs) => <String>[
    proot.path,
    '--kill-on-exit',
    '--link2symlink',
    '-0',
    '-r',
    rootfs.path,
    '-b',
    '/dev',
    '-b',
    '/proc',
    '-b',
    '/sys',
    '-w',
    OcRuntimeConfig.workspace,
    '/usr/bin/env',
    '-i',
    ..._envEntries(guestEnvironment),
    '/bin/sh',
    '-c',
    buildStartScript(),
  ];

  List<String> buildInstallCommand(File proot, Directory rootfs) => <String>[
    proot.path,
    '--kill-on-exit',
    '--link2symlink',
    '-0',
    '-r',
    rootfs.path,
    '-b',
    '/dev',
    '-b',
    '/proc',
    '-b',
    '/sys',
    '-w',
    OcRuntimeConfig.workspace,
    '/usr/bin/env',
    '-i',
    ..._envEntries(guestEnvironment),
    '/bin/sh',
    '-c',
    buildInstallScript(),
  ];

  /// Runs the GPU diagnostics inside the guest. Never throws: a failed probe
  /// is a valid result (`probeError`) and the UI reports it honestly.
  Future<GpuStatus> probeGpu() async {
    final File? proot = prootBinary;
    if (!installer.isInstalled || proot == null) {
      return const GpuStatus(probeError: 'Ambiente Debian não instalado');
    }
    _ensureProotTmpDir();
    final List<String> command = buildProbeCommand(proot, installer.rootfs);
    try {
      final Process process = await Process.start(
        command.first,
        command.sublist(1),
        workingDirectory: baseDir.path,
        environment: prootEnvironment,
        runInShell: false,
      );
      final StringBuffer out = StringBuffer();
      final Future<void> stdout = process.stdout
          .transform(const _LineDecoder())
          .forEach((String line) {
            out.writeln(line);
          });
      final Future<void> stderr = process.stderr
          .transform(const _LineDecoder())
          .forEach(_log);
      final int code = await process.exitCode.timeout(
        const Duration(seconds: 30),
      );
      await Future.wait<void>(<Future<void>>[stdout, stderr]);
      final GpuStatus status = parseGpuProbe(out.toString());
      _log('GPU: ${status.summary}');
      if (code != 0) {
        return GpuStatus(
          deviceNode: status.deviceNode,
          vulkanLoader: status.vulkanLoader,
          turnipIcd: status.turnipIcd,
          zinkDriver: status.zinkDriver,
          renderer: status.renderer,
          apiVersion: status.apiVersion,
          probeError: 'sonda saiu com código $code',
        );
      }
      return status;
    } catch (error) {
      _log('GPU: falha na sonda: $error');
      return GpuStatus(probeError: '$error');
    }
  }

  /// Exact proot argv used for the GPU probe. Exposed for tests.
  List<String> buildProbeCommand(File proot, Directory rootfs) => <String>[
    proot.path,
    '--kill-on-exit',
    '--link2symlink',
    '-0',
    '-r',
    rootfs.path,
    '-b',
    '/dev',
    '-b',
    '/proc',
    '-b',
    '/sys',
    '-w',
    OcRuntimeConfig.workspace,
    '/usr/bin/env',
    '-i',
    ..._envEntries(guestEnvironment),
    '/bin/sh',
    '-c',
    buildGpuProbeScript(),
  ];

  /// Installs the guest packages with visible output. Caller shows progress.
  /// Throws [X11ServerException] with the last output lines on failure.
  Future<void> installPackages() async {
    final File? proot = prootBinary;
    if (!installer.isInstalled || proot == null) {
      throw const X11ServerException(
        'Ambiente Debian não instalado. Instale o ambiente na tela Ambiente '
        'antes de instalar os pacotes X11.',
      );
    }
    _ensureProotTmpDir();
    final List<String> command = buildInstallCommand(proot, installer.rootfs);
    _log('apt-get: instalando Xvfb/x11vnc no rootfs…');
    final Process process = await Process.start(
      command.first,
      command.sublist(1),
      workingDirectory: baseDir.path,
      environment: prootEnvironment,
      runInShell: false,
    );
    final Future<void> stdout = process.stdout
        .transform(const _LineDecoder())
        .listen(_log)
        .asFuture<void>();
    final Future<void> stderr = process.stderr
        .transform(const _LineDecoder())
        .listen(_log)
        .asFuture<void>();
    final int code = await process.exitCode;
    await Future.wait<void>(<Future<void>>[stdout, stderr]);
    if (code != 0) {
      throw X11ServerException(
        'apt-get falhou (código $code). Verifique a conexão e os logs.\n'
        '${_logTail.trim()}',
      );
    }
    if (!packages().isReady) {
      throw X11ServerException(
        'apt-get terminou, mas ${packages().missingSummary} não foi encontrado '
        'no rootfs. Verifique os logs.',
      );
    }
    _log('Pacotes X11 instalados.');
  }

  /// Starts Xvfb + x11vnc and waits until the VNC port accepts connections.
  Future<void> start() async {
    final File? proot = prootBinary;
    if (!installer.isInstalled || proot == null) {
      throw const X11ServerException(
        'Ambiente Debian não instalado. Use a tela Ambiente para instalar.',
      );
    }
    final X11Packages installed = packages();
    if (!installed.isReady) {
      throw X11ServerException(
        'Pacotes X11 ausentes no rootfs (${installed.missingSummary}). '
        'Toque em "Instalar pacotes X11" nesta tela para executar '
        '`apt-get install -y xvfb x11vnc` dentro do rootfs.',
      );
    }
    _ensureProotTmpDir();
    _emit(X11ServerState.starting);

    final List<String> command = buildCommand(proot, installer.rootfs);
    final Process process = await Process.start(
      command.first,
      command.sublist(1),
      workingDirectory: baseDir.path,
      environment: prootEnvironment,
      runInShell: false,
    );
    _process = process;
    process.stdout
        .transform(const _LineDecoder())
        .listen(_log, cancelOnError: false);
    process.stderr
        .transform(const _LineDecoder())
        .listen(_log, cancelOnError: false);
    process.exitCode.then((int code) {
      if (identical(_process, process)) _process = null;
      _log('Servidor X11 encerrado (código $code)');
      _emit(X11ServerState.stopped);
    });

    try {
      await _waitForPort();
      _emit(X11ServerState.running);
      _log('X11 pronto: DISPLAY=$display, VNC em 127.0.0.1:$rfbPort');
    } catch (error) {
      await stop();
      _emit(X11ServerState.failed);
      rethrow;
    }
  }

  Future<void> _waitForPort() async {
    final DateTime deadline = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(deadline)) {
      if (_process == null) {
        throw const X11ServerException(
          'O processo X11 encerrou antes de abrir a porta VNC. Logs:\n'
          '$_logTail',
        );
      }
      try {
        final Socket probe = await Socket.connect(
          '127.0.0.1',
          rfbPort,
          timeout: const Duration(milliseconds: 400),
        );
        probe.destroy();
        return;
      } on SocketException catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    throw X11ServerException(
      'A porta VNC $rfbPort não abriu em 15 s. Logs:\n${_logTail.trim()}',
    );
  }

  Future<void> stop() async {
    final Process? process = _process;
    _process = null;
    if (process == null) {
      _emit(X11ServerState.stopped);
      return;
    }
    try {
      await process.stdin.close().catchError((_) => process.stdin);
      process.kill();
      try {
        await process.exitCode.timeout(const Duration(seconds: 2));
      } on TimeoutException {
        process.kill(ProcessSignal.sigkill);
      }
    } catch (error) {
      _log('Falha ao parar o servidor X11: $error');
    }
    _emit(X11ServerState.stopped);
  }

  void dispose() {
    if (!_logs.isClosed) _logs.close();
    if (!_states.isClosed) _states.close();
  }
}

/// Splits child output into lines so the UI log stays readable.
class _LineDecoder extends StreamTransformerBase<List<int>, String> {
  const _LineDecoder();

  @override
  Stream<String> bind(Stream<List<int>> stream) {
    final StreamController<String> out = StreamController<String>.broadcast();
    final List<int> pending = <int>[];
    stream.listen(
      (List<int> chunk) {
        pending.addAll(chunk);
        int newline = pending.indexOf(10);
        while (newline >= 0) {
          final String line = String.fromCharCodes(pending.sublist(0, newline));
          pending.removeRange(0, newline + 1);
          if (line.trim().isNotEmpty) out.add(line.trimRight());
          newline = pending.indexOf(10);
        }
      },
      onDone: () {
        if (pending.isNotEmpty) {
          out.add(String.fromCharCodes(pending).trimRight());
        }
        out.close();
      },
      onError: out.addError,
      cancelOnError: false,
    );
    return out.stream;
  }
}
