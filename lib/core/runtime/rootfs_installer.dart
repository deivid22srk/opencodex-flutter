/// Rootfs installer — Dart port of the 6-step flow in `RootfsInstaller.kt`,
/// plus proot and the official Codex binary download, using package:archive
/// for the POSIX tar extraction (dirs, symlinks, permissions).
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
  InstallProgress({required this.step, required this.fraction, this.detail});
  final InstallStep step;
  final double fraction;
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

  /// Runs the whole install pipeline, emitting progress per step.
  Future<void> install({
    void Function(InstallProgress p)? onProgress,
    CancelToken? cancelToken,
  }) async {
    await cacheDir.create(recursive: true);
    await prootDir.create(recursive: true);

    if (!rootfs.existsSync()) {
      await _downloadAndExtract(
        step: InstallStep.rootfs,
        url: OcRuntimeConfig.rootfsUrl,
        sha256: OcRuntimeConfig.rootfsSha256,
        dest: rootfs,
        cacheName: 'rootfs-debian-arm64.tar.gz',
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
    }

    if (!prootBinary.existsSync()) {
      await _downloadAndExtract(
        step: InstallStep.proot,
        url: OcRuntimeConfig.prootUrl,
        sha256: null, // sidecar .sha256 fallback
        shaUrl: OcRuntimeConfig.prootShaUrl,
        dest: prootDir,
        cacheName: 'proot-arm64.tar.gz',
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
    }

    if (!codexBinary.existsSync()) {
      await _downloadAndExtract(
        step: InstallStep.codex,
        url: OcRuntimeConfig.codexUrl,
        sha256: OcRuntimeConfig.codexSha256,
        dest: rootfs,
        cacheName: 'codex-musl.tar.gz',
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
    }

    if (!codeModeHostBinary.existsSync()) {
      await _downloadAndExtract(
        step: InstallStep.codeModeHost,
        url: OcRuntimeConfig.codeModeHostUrl,
        sha256: OcRuntimeConfig.codeModeHostSha256,
        dest: rootfs,
        cacheName: 'codex-code-mode-host.tar.gz',
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
    }
    onProgress?.call(InstallProgress(step: InstallStep.resolv, fraction: 0.9));
    await _writeResolvConf();

    onProgress?.call(InstallProgress(step: InstallStep.config, fraction: 0.95));
    await _ensureConfigToml();

    onProgress?.call(InstallProgress(step: InstallStep.config, fraction: 1.0));
    await _chmodExec(codexBinary);
    await _chmodExec(codeModeHostBinary);
    await _chmodExec(prootBinary);
    await _chmodExec(prootLoader);
  }

  /// Imports a user-provided `codex musl.tar.gz` from the device (parity with
  /// "Importar codex musl.tar.gz do dispositivo").
  Future<void> importCodexTarGz(String archivePath) async {
    await _extractTarGz(File(archivePath), rootfs);
    await _chmodExec(codexBinary);
  }

  Future<void> _downloadAndExtract({
    required InstallStep step,
    required String url,
    required Directory dest,
    required String cacheName,
    String? sha256,
    String? shaUrl,
    void Function(InstallProgress p)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final String archivePath = '${cacheDir.path}/$cacheName';

    // A cache hit skips the network entirely.
    if (sha256 != null && File(archivePath).existsSync()) {
      try {
        await _extractTarGz(File(archivePath), dest);
        onProgress?.call(InstallProgress(step: step, fraction: 1.0));
        return;
      } catch (_) {
        await File(archivePath).delete().catchError((_) => File(archivePath));
      }
    }

    String? expected = sha256;
    if (expected == null && shaUrl != null) {
      try {
        final String sidecar = await _downloader.fetchText(shaUrl);
        expected = sidecar.trim().split(' ').first;
      } catch (_) {}
    }

    await _downloader.download(
      url,
      archivePath,
      sha256: expected,
      cancelToken: cancelToken,
      onProgress: (DownloadProgress p) {
        onProgress?.call(
          InstallProgress(
            step: step,
            fraction: 0.1 + 0.4 * p.fraction,
            detail: '${p.bytes ~/ (1024 * 1024)} MB',
          ),
        );
      },
    );
    onProgress?.call(InstallProgress(step: step, fraction: 0.6));
    await _extractTarGz(File(archivePath), dest);
    onProgress?.call(InstallProgress(step: step, fraction: 1.0));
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
      'nameserver 8.8.8.8\nnameserver 1.1.1.1\noptions timeout:3 attempts:2\n',
    );
  }

  Future<void> _ensureConfigToml() async {
    final File config = File('${rootfs.path}/root/.codex/config.toml');
    await config.parent.create(recursive: true);
    if (!config.existsSync()) {
      await config.writeAsString(_defaultConfigToml);
    }
  }

  /// Mirrors the documented D8 decision: under proot the Codex sandbox modes
  /// cannot isolate, so the default is `danger-full-access` + `on-request`,
  /// and the human barrier is the approval sheet.
  static const String _defaultConfigToml = '''
# Written by OpenCodex Flutter
approval_policy = "on-request"
sandbox_mode = "danger-full-access"
''';

  Future<void> _chmodExec(File f) async {
    if (!f.existsSync()) return;
    try {
      await Process.run('chmod', <String>['755', f.path]);
    } catch (_) {}
  }
}
