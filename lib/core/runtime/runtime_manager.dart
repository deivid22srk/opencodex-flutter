/// Owns the single proot process that hosts `codex app-server` — Dart port of
/// `RuntimeManager.kt` using dart:io Process + ProcessTransport.
///
/// Command shape (documented in the original project):
/// ```
/// proot --kill-on-exit --link2symlink -0 -r <rootfs>
///       -b /dev -b /proc -b /sys -w /root/workspace
///       /usr/bin/env -i <env entries> /usr/local/bin/codex app-server
///       --listen stdio://
/// ```
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../codex/json_line_parser.dart';
import '../codex/process_transport.dart';
import '../config/app_settings.dart';
import 'rootfs_installer.dart';
import 'runtime_config.dart';
import 'gpu_acceleration.dart';

class ProotTransport implements ProcessTransport {
  ProotTransport(
    this._baseDir, {
    this.childEnvironment = const <String, String>{},
  });

  final Directory _baseDir;
  final Map<String, String> childEnvironment;
  RootfsInstaller? _realInstaller;

  Process? _process;
  final StreamController<String> _lines = StreamController<String>.broadcast();
  final StreamController<String> _logs = StreamController<String>.broadcast();
  final StreamController<int> _exited = StreamController<int>.broadcast();

  /// Rolling tail of the child's stderr (last ~1200 chars) — included in the
  /// [exitSummary] so failures like "proot: can't create temporary directory"
  /// reach the UI instead of an opaque "runtime exited".
  String _stderrTail = '';
  String? _exitSummary;

  @override
  Stream<String> get lines => _lines.stream;
  @override
  Stream<String> get logs => _logs.stream;
  @override
  Stream<int> get exited => _exited.stream;
  @override
  String? get exitSummary => _exitSummary;
  @override
  bool get isRunning => _process != null;

  /// proot needs an existing writable directory in PROOT_TMP_DIR. Without it
  /// the binary falls back to /data/local/tmp, where Android's SELinux policy
  /// denies the writability probe ("tests" subdir) and proot exits on the
  /// spot — the exact cause of every "Bad state: runtime exited" on login.
  /// The original Kotlin app mkdirs() this directory before every start
  /// (RuntimeManager.kt); the Dart port must do the same.
  Directory get prootTmpDir => Directory('${_baseDir.path}/proot-tmp');

  void _ensureProotTmpDir() {
    final Directory tmp = prootTmpDir;
    if (!tmp.existsSync()) {
      tmp.createSync(recursive: true);
    }
  }

  RootfsInstaller get _installer =>
      _realInstaller ??= RootfsInstaller(_baseDir);

  Future<RootfsInstaller> ensureInstalled() async {
    if (!_installer.isInstalled) {
      await _installer.install();
    }
    return _installer;
  }

  @override
  Future<void> start() async {
    if (isRunning) return;
    // Never silently install from start(): the environment must be set up
    // through the explicit install flow so the user sees progress and the
    // foreground service keeps the process alive.
    final RootfsInstaller installer = _installer;
    if (!installer.isInstalled) {
      throw StateError(
        'Ambiente não instalado — rode a instalação na tela Ambiente',
      );
    }
    final File? proot = _prootExecutable();
    if (proot == null) {
      throw StateError('PRoot não encontrado');
    }
    if (!installer.codexBinary.existsSync()) {
      throw StateError('Binário do Codex ausente — reinstale o ambiente');
    }

    // MUST exist before the spawn: proot refuses to run without it (see
    // [prootTmpDir] / [_ensureProotTmpDir]).
    _ensureProotTmpDir();

    // A fresh run gets a fresh summary and tail.
    _exitSummary = null;
    _stderrTail = '';

    final List<String> command = buildCommand(proot, installer.rootfs);
    final Process process = await Process.start(
      command.first,
      command.sublist(1),
      workingDirectory: _baseDir.path,
      environment: prootEnv(installer),
      runInShell: false,
      mode: ProcessStartMode.normal,
    );
    _process = process;

    final JsonLineParser parser = JsonLineParser();
    process.stdout
        .transform(const _Utf8ChunkDecoder())
        .listen(
          (String chunk) {
            for (final String line in parser.feed(chunk)) {
              if (line.trim().isNotEmpty) _lines.add(line);
            }
          },
          onDone: () {
            for (final String line in parser.flush()) {
              if (line.trim().isNotEmpty) _lines.add(line);
            }
          },
          cancelOnError: false,
        );

    process.stderr.transform(const _Utf8ChunkDecoder()).listen((String chunk) {
      _logs.add(chunk);
      _stderrTail = (_stderrTail + chunk);
      if (_stderrTail.length > 1200) {
        _stderrTail = _stderrTail.substring(_stderrTail.length - 1200);
      }
    }, cancelOnError: false);

    process.exitCode.then((int code) {
      _process = null;
      _exitSummary = _summarizeExit(code);
      _exited.add(code);
    });
  }

  @override
  Future<void> send(String line) async {
    final Process? p = _process;
    if (p == null) throw StateError('Runtime não está em execução');
    p.stdin.writeln(line);
    await p.stdin.flush();
  }

  @override
  Future<void> stop() async {
    final Process? p = _process;
    _process = null;
    if (p != null) {
      await p.stdin.close().catchError((_) => p.stdin);
      p.kill();
      try {
        await p.exitCode.timeout(const Duration(seconds: 2));
      } on TimeoutException {
        p.kill(ProcessSignal.sigkill);
      }
    }
  }

  /// One-line summary for [exitSummary]: exit code + stderr tail (collapsed,
  /// capped) so the UI can show the real reason (e.g. proot temp-dir errors).
  String _summarizeExit(int code) {
    final String tail = _stderrTail
        .trim()
        .replaceAll('\r', '')
        .split('\n')
        .where((String l) => l.trim().isNotEmpty)
        .join(' | ');
    if (tail.isEmpty) return 'código $code';
    final String short = tail.length > 300
        ? '…${tail.substring(tail.length - 300)}'
        : tail;
    return 'código $code — $short';
  }

  File? _prootExecutable() {
    final File so = File('${prootDir.path}/libproot.so');
    final File loader = File('${prootDir.path}/libproot-loader.so');
    if (so.existsSync() && loader.existsSync()) return so;
    return null;
  }

  Directory get prootDir => Directory('${_baseDir.path}/proot');

  /// The exact child command, exposed for tests (asserts no secrets leak).
  List<String> buildCommand(File proot, Directory rootfs) {
    return <String>[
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
      ...childEnvironment.entries.map(
        (MapEntry<String, String> e) => '${e.key}=${e.value}',
      ),
      '/usr/local/bin/codex',
      'app-server',
      '--listen',
      'stdio://',
    ];
  }

  /// proot host env: loader + tmp dir + no seccomp (same as RuntimeManager).
  /// The tmp dir is created in [start]; this getter stays side-effect free.
  Map<String, String> prootEnv(RootfsInstaller installer) {
    return <String, String>{
      'PROOT_LOADER': '${installer.prootDir.path}/libproot-loader.so',
      'PROOT_TMP_DIR': prootTmpDir.path,
      'PROOT_NO_SECCOMP': '1',
    };
  }
}

/// Default deterministic non-interactive child environment (BUG-001c) —
/// single source of truth so tests can assert no secrets hit disk.
///
/// The GPU variables are part of the defaults on purpose: `codex app-server`
/// runs shell commands in this environment, so the agent's own graphical tests
/// reach the Adreno GPU through the same Zink → Turnip path Termux uses
/// (see `runtime/gpu_acceleration.dart`). They are inert when the guest has no
/// Mesa installed.
Map<String, String> defaultChildEnvironment({
  String? providerKey,
  String? githubToken,
  String? turnipIcd,
}) {
  return <String, String>{
    'HOME': '/root',
    'LANG': 'C.UTF-8',
    'LC_ALL': 'C.UTF-8',
    'TERM': 'dumb',
    'PATH': '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
    'CODEX_HOME': '/root/.codex',
    'USER': 'root',
    'LOGNAME': 'root',
    'SHELL': '/bin/bash',
    'TMPDIR': '/tmp',
    'DEBIAN_FRONTEND': 'noninteractive',
    ...gpuEnvironment(turnipIcd: turnipIcd),
    if (providerKey != null && providerKey.isNotEmpty)
      OcRuntimeConfig.providerKeyEnv: providerKey,
    if (githubToken != null && githubToken.isNotEmpty) ...<String, String>{
      'GITHUB_TOKEN': githubToken,
      // Let ordinary `git push https://github.com/...` use the secure token
      // injected into this process. Only disclose it to github.com requests.
      'GIT_CONFIG_COUNT': '1',
      'GIT_CONFIG_KEY_0': 'credential.helper',
      'GIT_CONFIG_VALUE_0': r'!f() { host=; while IFS= read -r line; do case "$line" in host=*) host=${line#host=};; esac; done; if [ "$host" = github.com ] && [ -n "$GITHUB_TOKEN" ]; then printf "%s\n" username=x-access-token "password=$GITHUB_TOKEN"; fi; }; f',
    },
  };
}

/// Resolves the app base dir (filesDir on Android) once.
Future<Directory> resolveRuntimeBaseDir() async {
  final Directory docs = await getApplicationSupportDirectory();
  return Directory('${docs.path}/runtime');
}

/// Builds a transport using persisted settings (provider key lives only in
/// the child environment — never on disk or logs).
Future<ProotTransport> createProotTransport(AppSettings settings) async {
  final Directory base = await resolveRuntimeBaseDir();
  // Resolve the Turnip ICD once the rootfs exists, so the agent's commands use
  // the exact guest path (absent on a fresh install → Mesa falls back to swrast).
  final RootfsInstaller installer = RootfsInstaller(base);
  final String? turnipIcd = installer.rootfs.existsSync()
      ? findTurnipIcd(installer.rootfs)
      : null;
  return ProotTransport(
    base,
    childEnvironment: defaultChildEnvironment(
      providerKey: settings.externalProviderKey,
      githubToken: settings.githubToken,
      turnipIcd: turnipIcd,
    ),
  );
}

/// UTF-8 chunk decoder tolerant of split multibyte sequences.
class _Utf8ChunkDecoder extends StreamTransformerBase<List<int>, String> {
  const _Utf8ChunkDecoder();

  @override
  Stream<String> bind(Stream<List<int>> stream) {
    final StreamController<String> out = StreamController<String>.broadcast();
    final _Utf8Accumulator acc = _Utf8Accumulator();
    stream.listen(
      (List<int> chunk) {
        final String? s = acc.feed(chunk);
        if (s != null && s.isNotEmpty) out.add(s);
      },
      onDone: () {
        final String tail = acc.flush();
        if (tail.isNotEmpty) out.add(tail);
        out.close();
      },
      onError: out.addError,
      cancelOnError: false,
    );
    return out.stream;
  }
}

class _Utf8Accumulator {
  final List<int> _pending = <int>[];
  final Utf8Codec _decoder = const Utf8Codec(allowMalformed: true);

  String? feed(List<int> chunk) {
    _pending.addAll(chunk);
    if (_pending.isEmpty) return null;
    // Decode only up to the last complete multibyte boundary.
    final int safe = _lastCompleteBoundary(_pending);
    if (safe <= 0) return null;
    final List<int> take = _pending.sublist(0, safe);
    _pending.removeRange(0, safe);
    return _decoder.decode(take);
  }

  String flush() {
    if (_pending.isEmpty) return '';
    final String s = _decoder.decode(_pending);
    _pending.clear();
    return s;
  }

  int _lastCompleteBoundary(List<int> b) {
    // Scan backwards for a lead byte that starts a complete sequence.
    for (int i = b.length - 1; i >= 0 && i >= b.length - 4; i--) {
      final int v = b[i];
      if (v < 0x80 || (v & 0xC0) == 0xC0) {
        // lead byte at i: sequence length determines completeness
        final int len = v < 0x80
            ? 1
            : (v & 0xE0) == 0xC0
            ? 2
            : (v & 0xF0) == 0xE0
            ? 3
            : (v & 0xF8) == 0xF0
            ? 4
            : 1;
        if (i + len <= b.length) return i + len;
        return i;
      }
    }
    return b.length;
  }
}
