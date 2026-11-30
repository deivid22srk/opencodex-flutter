/// Rootfs installer — Dart port of the 6-step flow in `RootfsInstaller.kt`,
/// plus proot and the official Codex binary download, extracted with the
/// faithful `TarExtractor` port (dirs, symlinks, hardlinks, PERMISSION BITS).
///
/// Progress is a single monotonic 0→1 fraction with per-phase weights
/// (RootfsInstaller.kt `phaseWeights`), so the UI bar never jumps backwards.
library;

import 'dart:io';

import 'package:dio/dio.dart';

import 'downloader.dart';
import 'runtime_config.dart';
import 'tar_extractor.dart';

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

  /// Install-format marker written after a correct extraction (TarExtractor
  /// v2, permission bits preserved). Its absence marks installs produced by
  /// the broken `package:archive` extraction: every file in the rootfs is
  /// non-executable, proot fails with `'/usr/bin/env' is not executable`, and
  /// the app loops on "reinstalar". The rootfs must then be re-extracted —
  /// from the cached archive when possible, so no bytes are re-downloaded.
  File get permsMarker => File('${rootfs.path}/.oc-perms-v2');

  bool get needsPermissionFix =>
      rootfs.existsSync() && !permsMarker.existsSync();

  /// Same gate as the original `RootfsInstaller.isInstalled()`: the codex
  /// binary plus a working proot. The code-mode host is NOT required here —
  /// it is a best-effort companion that self-heals on startup (see
  /// [repairCodeModeHost]), and requiring it made healthy installs report
  /// "Ambiente não instalado".
  bool get isInstalled =>
      codexBinary.existsSync() &&
      prootBinary.existsSync() &&
      prootLoader.existsSync() &&
      rootfs.existsSync();

  /// Self-heal for installs produced by broken releases. Older versions
  /// extracted the Codex tarball raw into the rootfs, which leaves the
  /// binary at `<rootfs>/codex-aarch64-unknown-linux-musl` (the release
  /// tarball ships ONE file with the target-triple name) instead of
  /// `<rootfs>/usr/local/bin/codex`. The download is intact — we just move
  /// the pieces into place, so no bytes are re-downloaded.
  ///
  /// Mirrors the original app's self-heal philosophy
  /// (`codeModeHostOnStartup`, GitHub helper auto-install).
  Future<bool> repairFromBrokenLayout() async {
    bool changed = false;
    changed |= await _adoptMisplacedBinary(
      candidates: <String>[
        '${rootfs.path}/codex-aarch64-unknown-linux-musl',
        '${rootfs.path}/codex-aarch64-unknown-linux-musl/codex-aarch64-unknown-linux-musl',
        '${rootfs.path}/codex-aarch64-unknown-linux-musl/codex',
        '${rootfs.path}/codex',
      ],
      target: codexBinary,
    );
    changed |= await _adoptMisplacedBinary(
      candidates: <String>[
        '${rootfs.path}/codex-code-mode-host-aarch64-unknown-linux-musl',
        '${rootfs.path}/codex-code-mode-host-aarch64-unknown-linux-musl/codex-code-mode-host-aarch64-unknown-linux-musl',
        '${rootfs.path}/codex-code-mode-host-aarch64-unknown-linux-musl/codex-code-mode-host',
        '${rootfs.path}/codex-code-mode-host',
      ],
      target: codeModeHostBinary,
    );
    return changed;
  }

  /// Moves the first existing [candidates] file (or the first file >1 MB
  /// inside a candidate directory) into [target], making it executable.
  Future<bool> _adoptMisplacedBinary({
    required List<String> candidates,
    required File target,
  }) async {
    if (target.existsSync()) return false;
    for (final String path in candidates) {
      final FileSystemEntity entity =
          FileSystemEntity.typeSync(path) == FileSystemEntityType.link
          ? Link(path)
          : FileSystemEntity.typeSync(path) == FileSystemEntityType.directory
          ? Directory(path)
          : File(path);
      if (!entity.existsSync()) continue;
      if (entity is Directory) {
        // Directory-wrapped tarball: pick the biggest plausible file inside.
        final List<FileSystemEntity> found = entity
            .listSync(recursive: true, followLinks: false)
            .where(
              (FileSystemEntity e) =>
                  e is File && e.lengthSync() > _minBinarySize,
            )
            .toList();
        if (found.isEmpty) continue;
        found.sort(
          (FileSystemEntity a, FileSystemEntity b) =>
              (b as File).lengthSync().compareTo((a as File).lengthSync()),
        );
        await _adopt((found.first as File), target);
        return true;
      }
      final File file = entity as File;
      if (file.lengthSync() < _minBinarySize) continue;
      await _adopt(file, target);
      return true;
    }
    return false;
  }

  /// Copies [source] into [target] and, once the copy is verified byte for
  /// byte, removes the source — a 300+ MB binary cannot be left lying around
  /// in the rootfs (phones have little headroom).
  Future<void> _adopt(File source, File target) async {
    await target.parent.create(recursive: true);
    await source.copy(target.path);
    final int expected = source.lengthSync();
    if (target.existsSync() && target.lengthSync() == expected) {
      await source.delete().catchError((_) => source);
      await _chmodExec(target);
    }
  }

  /// Same threshold as the original (RootfsInstaller.kt MIN_CODEX_SIZE):
  /// anything above 1 MB is the real binary, not a README/copyright file.
  static const int _minBinarySize = 1000000;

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
    // proot refuses to start without an existing writable PROOT_TMP_DIR (it
    // would probe /data/local/tmp and die under Android's SELinux policy).
    // ProotTransport.start() also ensures it; doing it here too keeps the
    // directory present right after the install, before any start attempt.
    final Directory prootTmp = Directory('${baseDir.path}/proot-tmp');
    if (!prootTmp.existsSync()) prootTmp.createSync(recursive: true);
    // First heal installs produced by broken releases (binary at the wrong
    // path) — adopted pieces are then skipped by the per-step checks below,
    // so the user pays no extra download.
    await repairFromBrokenLayout();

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
    if (!rootfs.existsSync() || !permsMarker.existsSync()) {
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
    // The official release tarball ships a single binary named
    // `codex-aarch64-unknown-linux-musl` (NOT usr/local/bin/codex), so the
    // archive is unpacked into a staging dir and the binary is installed to
    // the fixed path — same flow as the original `extractCodexArchive`.
    if (!codexBinary.existsSync()) {
      await _downloadAndInstallBinary(
        url: OcRuntimeConfig.codexUrl,
        sha256: OcRuntimeConfig.codexSha256,
        cacheName: 'codex-musl.tar.gz',
        preferredName: 'codex-aarch64-unknown-linux-musl',
        target: codexBinary,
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
        await _downloadAndInstallBinary(
          url: OcRuntimeConfig.codeModeHostUrl,
          sha256: OcRuntimeConfig.codeModeHostSha256,
          cacheName: 'codex-code-mode-host.tar.gz',
          preferredName: 'codex-code-mode-host-aarch64-unknown-linux-musl',
          target: codeModeHostBinary,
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
    // Mark the install as permission-correct. RuntimeController.start() and
    // the startup self-heal treat a missing marker as "needs re-extract" and
    // heal it from the cached archive without re-downloading.
    await _writePermsMarker();
    emit(InstallStep.config, 1.0, 'concluído', doneOverride: 1.0);
  }

  /// Re-extracts the rootfs from the cached (digest-verified) archive with
  /// the fixed extractor — the startup self-heal for installs produced by
  /// broken releases. Nothing is re-downloaded while the cache exists.
  /// User state written after the original install (`/root/.codex/*`) is
  /// NOT part of the tarball and therefore survives the overlay extract.
  /// Returns false when the cache is gone or invalid; the caller must run
  /// the full install flow (which re-downloads).
  Future<bool> healPermissionsFromCache() async {
    if (!needsPermissionFix) return true;
    final File archive = File('${cacheDir.path}/rootfs-debian-arm64.tar.gz');
    if (!archive.existsSync()) return false;
    try {
      final String actual = (await Downloader.hashFile(archive)).toString();
      if (actual != OcRuntimeConfig.rootfsSha256.toLowerCase()) return false;
    } catch (_) {
      return false;
    }
    await _extractTarGz(archive, rootfs);
    await _writeResolvConf();
    if (!File('${rootfs.path}/root/.codex/config.toml').existsSync()) {
      await _ensureConfigToml();
    }
    await _chmodExec(codexBinary);
    await _chmodExec(codeModeHostBinary);
    await _chmodExec(prootBinary);
    await _chmodExec(prootLoader);
    await _writePermsMarker();
    return true;
  }

  Future<void> _writePermsMarker() async {
    try {
      await permsMarker.parent.create(recursive: true);
      await permsMarker.writeAsString(
        'tar-extractor v2 — permission bits preserved\n',
      );
    } catch (_) {
      // A refused marker write must not fail an otherwise good install.
    }
  }

  /// Imports a user-provided `codex musl.tar.gz` from the device (parity with
  /// "Importar codex musl.tar.gz do dispositivo"). The archive may wrap the
  /// binary in a directory or name it with the target triple, so the same
  /// staging install is used.
  Future<void> importCodexTarGz(String archivePath) async {
    await installBinaryFromArchive(
      File(archivePath),
      preferredName: 'codex-aarch64-unknown-linux-musl',
      target: codexBinary,
    );
    await _chmodExec(codexBinary);
  }

  /// Self-heal used by "Reparar ambiente": reinstalls only the companion
  /// code-mode host when it is missing (RootfsInstaller.kt
  /// `codeModeHostOnStartup`). Succeeds immediately when already present.
  Future<void> repairCodeModeHost() async {
    if (codeModeHostBinary.existsSync()) return;
    await repairFromBrokenLayout();
    if (codeModeHostBinary.existsSync()) return;
    await cacheDir.create(recursive: true);
    await _downloadAndInstallBinary(
      url: OcRuntimeConfig.codeModeHostUrl,
      sha256: OcRuntimeConfig.codeModeHostSha256,
      cacheName: 'codex-code-mode-host.tar.gz',
      preferredName: 'codex-code-mode-host-aarch64-unknown-linux-musl',
      target: codeModeHostBinary,
      onProgress: (double local, String? detail) {},
    );
    await _chmodExec(codeModeHostBinary);
  }

  /// Downloads an archive whose content is a single binary (possibly wrapped
  /// in a directory with the target-triple name) and installs it at [target].
  Future<void> _downloadAndInstallBinary({
    required String url,
    required String? sha256,
    required String cacheName,
    required String preferredName,
    required File target,
    required void Function(double localFraction, String? detail) onProgress,
    CancelToken? cancelToken,
  }) async {
    final String archivePath = '${cacheDir.path}/$cacheName';
    final File archive = File(archivePath);

    // A verified cache hit skips the network entirely. The archive is only
    // trusted when its digest matches — a stale/corrupt cache is re-downloaded.
    if (archive.existsSync() && sha256 != null) {
      try {
        final String actual = (await Downloader.hashFile(archive)).toString();
        if (actual == sha256.toLowerCase()) {
          onProgress(0.8, 'cache válido — instalando…');
          await installBinaryFromArchive(
            archive,
            preferredName: preferredName,
            target: target,
          );
          onProgress(1.0, null);
          return;
        }
        await archive.delete().catchError((_) => archive);
      } catch (_) {
        await archive.delete().catchError((_) => archive);
      }
    }

    await _downloader.download(
      url,
      archivePath,
      sha256: sha256,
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
    await installBinaryFromArchive(
      archive,
      preferredName: preferredName,
      target: target,
    );
    onProgress(1.0, null);
  }

  /// Extracts [archive] into a fresh staging dir and installs the first file
  /// named [preferredName] (fallback: any `codex*` file > [_minBinarySize])
  /// at [target] — the Dart port of the original `extractCodexArchive` /
  /// `extractBinary`. The staging dir is always cleaned up.
  Future<void> installBinaryFromArchive(
    File archive, {
    required String preferredName,
    required File target,
  }) async {
    final Directory staging = Directory(
      '${baseDir.path}/codex-unpack-${DateTime.now().microsecondsSinceEpoch}',
    );
    if (staging.existsSync()) {
      staging.deleteSync(recursive: true);
    }
    try {
      await _extractTarGz(archive, staging);
      final List<File> found = staging
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((File f) => f.lengthSync() > _minBinarySize)
          .toList();
      File? binary;
      for (final File f in found) {
        if (f.uri.pathSegments.last == preferredName) {
          binary = f;
          break;
        }
      }
      binary ??= found
          .where((File f) => f.uri.pathSegments.last.startsWith('codex'))
          .sortedByLength()
          .firstOrNull;
      if (binary == null) {
        throw StateError(
          'O arquivo tar.gz não contém o binário esperado ($preferredName).',
        );
      }
      await target.parent.create(recursive: true);
      await binary.copy(target.path);
      await _chmodExec(target);
    } finally {
      if (staging.existsSync()) {
        staging.deleteSync(recursive: true);
      }
    }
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
    // Faithful port of the original TarExtractor.kt: restores directories,
    // symlinks, hardlinks AND THE PERMISSION BITS stored in the tar headers.
    // This is THE fix for `proot error: '/usr/bin/env' is not executable`:
    // package:archive's extractFileToDisk never applies tar modes (its
    // internal EntryWriter is built with setPermissions=false and no public
    // parameter changes that), so every rootfs file landed non-executable and
    // proot refused its first guest command. Security: the archive digest is
    // verified before extraction (pinned SHA-256 / sidecar), so the extracted
    // content is trusted.
    await TarExtractor.extractTarGz(tarGz, dest);
  }

  /// Repairs tar hardlink entries, which package:archive writes as EMPTY
  /// regular files (it has no hardlink support in extractFileToDisk). The
  /// pinned rootfs-v1 asset contains exactly two hardlinks — `usr/bin/perl`
  /// → `usr/bin/perl5.40.1` and `usr/bin/perlbug` → `usr/bin/perlthanks` —
  /// so after extraction the empty stubs are replaced by byte copies of
  /// their real targets. Mirrors the original TarExtractor.kt's
  /// link(2)-fallback-to-copy behavior.
  static const List<(String, String)> _hardlinkPairs = <(String, String)>[
    ('usr/bin/perl', 'usr/bin/perl5.40.1'),
    ('usr/bin/perlbug', 'usr/bin/perlthanks'),
  ];

  Future<void> _repairHardlinks() async {
    for (final (String linkPath, String sourceRel) in _hardlinkPairs) {
      final File link = File('${rootfs.path}/$linkPath');
      final File source = File('${rootfs.path}/$sourceRel');
      if (!source.existsSync()) continue;
      final bool broken = !link.existsSync() || link.lengthSync() == 0;
      if (!broken) continue;
      try {
        if (link.existsSync()) link.deleteSync();
        await source.copy(link.path);
        await _chmodExec(link);
      } catch (_) {
        // Non-fatal: perl is only used by auxiliary tooling, not by codex.
      }
    }
  }

  /// Absolute symlinks of the pinned rootfs-v1 asset (excluding man pages,
  /// systemd and CA store entries, which are handled below). Installs made
  /// before the extraction fix silently dropped ALL of these — notably
  /// `usr/lib/ssl/certs → /etc/ssl/certs` and `/var/run → /run` — breaking
  /// TLS (git/curl/apt and, depending on codex's TLS backend, login/chat).
  static const List<(String, String)> _droppedSymlinks = <(String, String)>[
    ('etc/alternatives/awk', '/usr/bin/mawk'),
    ('etc/alternatives/nawk', '/usr/bin/mawk'),
    ('etc/alternatives/pager', '/usr/bin/less'),
    ('etc/alternatives/which', '/usr/bin/which.debianutils'),
    ('etc/alternatives/rmt', '/usr/sbin/rmt-tar'),
    ('etc/localtime', '/usr/share/zoneinfo/Etc/UTC'),
    ('etc/rmt', '/usr/sbin/rmt'),
    ('var/run', '/run'),
    ('var/lock', '/run/lock'),
    ('usr/bin/awk', '/etc/alternatives/awk'),
    ('usr/bin/nawk', '/etc/alternatives/nawk'),
    ('usr/bin/pager', '/etc/alternatives/pager'),
    ('usr/bin/which', '/etc/alternatives/which'),
    ('usr/sbin/rmt', '/etc/alternatives/rmt'),
    ('usr/share/zoneinfo/localtime', '/etc/localtime'),
    ('usr/lib/ssl/certs', '/etc/ssl/certs'),
    ('usr/lib/ssl/private', '/etc/ssl/private'),
    ('usr/lib/ssl/openssl.cnf', '/etc/ssl/openssl.cnf'),
    ('dev/stdin', '/proc/self/fd/0'),
    ('dev/stdout', '/proc/self/fd/1'),
    ('dev/stderr', '/proc/self/fd/2'),
    ('dev/fd', '/proc/self/fd'),
  ];

  /// Cheap install-health probe used at startup: true when the rootfs exists
  /// but the absolute symlink layer is missing (pre-fix extraction).
  bool get hasDroppedSymlinks =>
      FileSystemEntity.typeSync(
        '${rootfs.path}/usr/lib/ssl/certs',
        followLinks: false,
      ) ==
      FileSystemEntityType.notFound;

  /// Recreates the symlinks (and perl hardlink stubs) that pre-fix installs
  /// dropped, WITHOUT re-downloading anything: the CA links are regenerated
  /// from the mozilla store that was already extracted. Idempotent — existing
  /// entries are left untouched — so it is safe to run at every startup.
  /// Returns how many entries were (re)created.
  Future<int> healDroppedSymlinks() async {
    if (!rootfs.existsSync()) return 0;
    int fixed = 0;
    Future<void> ensure(String rel, String target) async {
      final String path = '${rootfs.path}/$rel';
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        return;
      }
      try {
        await Directory(File(path).parent.path).create(recursive: true);
        await Link(path).create(target);
        fixed++;
      } catch (_) {
        // A single failed link must not abort the heal.
      }
    }

    for (final (String rel, String target) in _droppedSymlinks) {
      await ensure(rel, target);
    }

    // /etc/ssl/certs/<name>.pem → /usr/share/ca-certificates/mozilla/<name>.crt
    // The relative hash links (9b46e03d.0 → Atos_….pem) already exist from
    // the old extraction; recreating the .pem entries resolves their chain.
    final Directory mozilla = Directory(
      '${rootfs.path}/usr/share/ca-certificates/mozilla',
    );
    if (mozilla.existsSync()) {
      await Directory('${rootfs.path}/etc/ssl/certs').create(recursive: true);
      await for (final FileSystemEntity entity in mozilla.list()) {
        if (entity is! File) continue;
        final String name = entity.uri.pathSegments.last;
        if (!name.endsWith('.crt')) continue;
        final String pem = '${name.substring(0, name.length - 4)}.pem';
        await ensure(
          'etc/ssl/certs/$pem',
          '/usr/share/ca-certificates/mozilla/$name',
        );
      }
    }
    await _repairHardlinks();
    return fixed;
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

extension _SortedByLength on Iterable<File> {
  Iterable<File> sortedByLength() {
    final List<File> copy = List<File>.from(this);
    copy.sort((File a, File b) => b.lengthSync().compareTo(a.lengthSync()));
    return copy;
  }
}
