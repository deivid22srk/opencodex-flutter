/// Rootfs installer — Dart port of the 6-step flow in `RootfsInstaller.kt`,
/// plus proot and the official Codex binary download, using package:archive
/// for the POSIX tar extraction (dirs, symlinks, permissions).
///
/// Progress is a single monotonic 0→1 fraction with per-phase weights
/// (RootfsInstaller.kt `phaseWeights`), so the UI bar never jumps backwards.
library;

import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:dio/dio.dart';

import 'downloader.dart';
import 'runtime_config.dart';

enum InstallStep {
  rootfs('Ambiente Debian (rootfs)'),
  proot('PRoot'),
  codex('Binário oficial do Codex'),
  codeModeHost('Host do code-mode'),
  resolv('DNS (resolv.conf)'),
  config('config.toml');

  const InstallStep(this.label);
  final String label;
}

class InstallProgress {
  InstallProgress({
    required this.step,
    required this.fraction,
    this.stepIndex = 0,
    this.stepCount = 6,
    this.detail,
  });
  final InstallStep step;

  /// Global, monotonic progress 0..1 across the whole install.
  final double fraction;

  /// 1-based index of the current step (for "etapa i de 6").
  final int stepIndex;
  final int stepCount;

  /// Human detail, e.g. "42 MB / 70 MB" or "extraindo…".
  final String? detail;
}

class RootfsInstaller {
  RootfsInstaller(this.baseDir);

  final Directory baseDir;
  final Downloader _downloader = Downloader();

  late final Directory rootfs = Directory('${baseDir.path}/rootfs');
  late final Directory prootDir = Directory('${baseDir.path}/proot');
  late final Directory cacheDir = Directory('${baseDir.path}/downloads');

  File get codexBinary => File('${rootfs.path}/usr/local/bin/codex');
  File get codeModeHostBinary =>
      File('${rootfs.path}/usr/local/bin/${OcRuntimeConfig.codeModeHostName}');
  File get prootBinary => File('${prootDir.path}/libproot.so');
  File get prootLoader => File('${prootDir.path}/libproot-loader.so');

  bool get isInstalled =>
      codexBinary.existsSync() &&
      codeModeHostBinary.existsSync() &&
      prootBinary.existsSync() &&
      rootfs.existsSync();

  /// Per-phase weights (sum = 1.0) — rootfs dominates, mirroring the original.
  static const Map<InstallStep, double> _weights = <InstallStep, double>{
    InstallStep.rootfs: 0.40,
    InstallStep.proot: 0.06,
    InstallStep.codex: 0.24,
    InstallStep.codeModeHost: 0.20,
    InstallStep.resolv: 0.02,
    InstallStep.config: 0.08,
  };

  /// Runs the whole install pipeline, emitting monotonic progress per step.
  Future<void> install({
    void Function(InstallProgress p)? onProgress,
    CancelToken? cancelToken,
  }) async {
    await cacheDir.create(recursive: true);
    await prootDir.create(recursive: true);

    final List<InstallStep> steps = <InstallStep>[
      InstallStep.rootfs,
      InstallStep.proot,
      InstallStep.codex,
      InstallStep.codeModeHost,
      InstallStep.resolv,
      InstallStep.config,
    ];
    double doneWeight = 0;
    void emit(
      InstallStep step,
      double localFraction,
      String? detail, {
      double? doneOverride,
    }) {
      final double weight = _weights[step] ?? 0.1;
      final double base = doneOverride ?? doneWeight;
      final double global = (base + weight * localFraction).clamp(0.0, 1.0);
      onProgress?.call(
        InstallProgress(
          step: step,
          fraction: global,
          stepIndex: steps.indexOf(step) + 1,
          stepCount: steps.length,
          detail: detail,
        ),
      );
    }

    // ---- rootfs ----
    if (!rootfs.existsSync()) {
      await _downloadAndExtract(
        step: InstallStep.rootfs,
        url: OcRuntimeConfig.rootfsUrl,
        sha256: OcRuntimeConfig.rootfsSha256,
        dest: rootfs,
        cacheName: 'rootfs-debian-arm64.tar.gz',
        onProgress: (double local, String? detail) =>
            emit(InstallStep.rootfs, local, detail),
        cancelToken: cancelToken,
      );
    } else {
      emit(InstallStep.rootfs, 1.0, 'já presente');
    }
    doneWeight += _weights[InstallStep.rootfs]!;

    // ---- proot ----
    if (!prootBinary.existsSync()) {
      await _downloadAndExtract(
        step: InstallStep.proot,
        url: OcRuntimeConfig.prootUrl,
        sha256: null, // sidecar .sha256 fallback
        shaUrl: OcRuntimeConfig.prootShaUrl,
        dest: prootDir,
        cacheName: 'proot-arm64.tar.gz',
        onProgress: (double local, String? detail) =>
            emit(InstallStep.proot, local, detail),
        cancelToken: cancelToken,
      );
    } else {
      emit(InstallStep.proot, 1.0, 'já presente');
    }
    doneWeight += _weights[InstallStep.proot]!;

    // ---- codex binary ----
    if (!codexBinary.existsSync()) {
      await _downloadAndExtract(
        step: InstallStep.codex,
        url: OcRuntimeConfig.codexUrl,
        sha256: OcRuntimeConfig.codexSha256,
        dest: rootfs,
        cacheName: 'codex-musl.tar.gz',
        onProgress: (double local, String? detail) =>
            emit(InstallStep.codex, local, detail),
        cancelToken: cancelToken,
      );
    } else {
      emit(InstallStep.codex, 1.0, 'já presente');
    }
    doneWeight += _weights[InstallStep.codex]!;

    // ---- code-mode host (companion binary; best effort like the original) ----
    if (!codeModeHostBinary.existsSync()) {
      try {
        await _downloadAndExtract(
          step: InstallStep.codeModeHost,
          url: OcRuntimeConfig.codeModeHostUrl,
          sha256: OcRuntimeConfig.codeModeHostSha256,
          dest: rootfs,
          cacheName: 'codex-code-mode-host.tar.gz',
          onProgress: (double local, String? detail) =>
              emit(InstallStep.codeModeHost, local, detail),
          cancelToken: cancelToken,
        );
      } catch (_) {
        // Do not fail setup: the app remains usable in chat-only mode.
        emit(InstallStep.codeModeHost, 1.0, 'opcional (falhou — chat ok)');
      }
    } else {
      emit(InstallStep.codeModeHost, 1.0, 'já presente');
    }
    doneWeight += _weights[InstallStep.codeModeHost]!;

    // ---- config ----
    emit(InstallStep.resolv, 0.5, 'resolv.conf');
    await _writeResolvConf();
    doneWeight += _weights[InstallStep.resolv]!;
    emit(InstallStep.config, 0.5, 'config.toml');
    await _ensureConfigToml();
    emit(InstallStep.config, 1.0, 'permissões');
    await _chmodExec(codexBinary);
    await _chmodExec(codeModeHostBinary);
    await _chmodExec(prootBinary);
    await _chmodExec(prootLoader);
    emit(InstallStep.config, 1.0, 'concluído', doneOverride: 1.0);
  }

  /// Imports a user-provided `codex musl.tar.gz` from the device (parity with
  /// "Importar codex musl.tar.gz do dispositivo").
  Future<void> importCodexTarGz(String archivePath) async {
    await _extractTarGz(File(archivePath), rootfs);
    await _chmodExec(codexBinary);
  }

  /// Self-heal used by "Reparar ambiente": reinstalls only the companion
  /// code-mode host when it is missing (RootfsInstaller.kt
  /// `codeModeHostOnStartup`). Succeeds immediately when already present.
  Future<void> repairCodeModeHost() async {
    if (codeModeHostBinary.existsSync()) return;
    await cacheDir.create(recursive: true);
    await _downloadAndExtract(
      step: InstallStep.codeModeHost,
      url: OcRuntimeConfig.codeModeHostUrl,
      sha256: OcRuntimeConfig.codeModeHostSha256,
      dest: rootfs,
      cacheName: 'codex-code-mode-host.tar.gz',
      onProgress: (double local, String? detail) {},
    );
    await _chmodExec(codeModeHostBinary);
  }

  Future<void> _downloadAndExtract({
    required InstallStep step,
    required String url,
    required Directory dest,
    required String cacheName,
    String? sha256,
    String? shaUrl,
    required void Function(double localFraction, String? detail) onProgress,
    CancelToken? cancelToken,
  }) async {
    final String archivePath = '${cacheDir.path}/$cacheName';
    final File archive = File(archivePath);

    // A verified cache hit skips the network entirely. The archive is only
    // trusted when its digest matches — a stale/corrupt cache is re-downloaded.
    if (archive.existsSync()) {
      final String? expected =
          sha256 ?? (shaUrl != null ? await _sidecarHash(shaUrl) : null);
      if (expected != null) {
        try {
          final String actual = (await Downloader.hashFile(archive)).toString();
          if (actual == expected.toLowerCase()) {
            onProgress(0.8, 'cache válido — extraindo…');
            await _extractTarGz(archive, dest);
            onProgress(1.0, null);
            return;
          }
          await archive.delete().catchError((_) => archive);
        } catch (_) {
          await archive.delete().catchError((_) => archive);
        }
      }
    }

    String? expected = sha256;
    if (expected == null && shaUrl != null) {
      expected = await _sidecarHash(shaUrl);
    }

    await _downloader.download(
      url,
      archivePath,
      sha256: expected,
      cancelToken: cancelToken,
      onProgress: (DownloadProgress p) {
        final int totalMb = p.total != null ? p.total! ~/ (1024 * 1024) : 0;
        final String detail = totalMb > 0
            ? '${p.bytes ~/ (1024 * 1024)} MB / $totalMb MB'
            : '${p.bytes ~/ (1024 * 1024)} MB';
        onProgress(0.75 * p.fraction.clamp(0.0, 1.0), detail);
      },
    );
    onProgress(0.8, 'extraindo…');
    await _extractTarGz(archive, dest);
    onProgress(1.0, null);
  }

  Future<String?> _sidecarHash(String shaUrl) async {
    try {
      final String sidecar = await _downloader.fetchText(shaUrl);
      final String hash = sidecar.trim().split(' ').first;
      return hash.length == 64 ? hash : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _extractTarGz(File tarGz, Directory dest) async {
    await dest.create(recursive: true);
    await extractFileToDisk(
      tarGz.path,
      dest.path,
      allowAbsoluteSymlinks: false,
      throwOnError: true,
    );
  }

  Future<void> _writeResolvConf() async {
    final File resolv = File('${rootfs.path}/etc/resolv.conf');
    await resolv.parent.create(recursive: true);
    await resolv.writeAsString(
      'nameserver 1.1.1.1\nnameserver 8.8.8.8\noptions timeout:3 attempts:2\n',
    );
  }

  Future<void> _ensureConfigToml() async {
    final File config = File('${rootfs.path}/root/.codex/config.toml');
    await config.parent.create(recursive: true);
    await config.writeAsString(_defaultConfigToml);
    final Directory ws = Directory('${rootfs.path}/root/workspace');
    if (!ws.existsSync()) await ws.create(recursive: true);
  }

  /// Mirrors the documented D8 decision: under proot the Codex sandbox modes
  /// cannot isolate, so the default is `danger-full-access` + `on-request`,
  /// and the human barrier is the approval sheet.
  static const String _defaultConfigToml = '''
# Gerado pelo OpenCodex. Sandbox nativo não funciona sob proot:
# o isolamento é o sandbox do Android + aprovações na UI.
sandbox_mode = "danger-full-access"
approval_policy = "on-request"
check_for_update_on_startup = false
model_reasoning_effort = "medium"
''';

  Future<void> _chmodExec(File f) async {
    if (!f.existsSync()) return;
    try {
      await Process.run('chmod', <String>['755', f.path]);
    } catch (_) {}
  }
}
