/// Streaming POSIX tar extractor — faithful Dart port of the original
/// project's `TarExtractor.kt` (app/opencodex/runtime/TarExtractor.kt).
///
/// WHY THIS EXISTS (the `'/usr/bin/env' is not executable` bug):
/// `package:archive`'s `extractFileToDisk` never applies the mode bits stored
/// in the tar headers — its internal `EntryWriter` is constructed with the
/// default `setPermissions = false` and the public extraction APIs have no
/// parameter to turn it on. A Debian rootfs extracted that way has NO
/// executable files, so proot (which runs fine, see the device log) refuses
/// its first guest command with
///   `proot error: '/usr/bin/env' is not executable`
/// and the app enters the install → start → exit → "reinstalar" loop.
///
/// The Kotlin original chmods every file with the tar's mode
/// (`Os.chmod(target.path, mode)`) — required by a Debian rootfs. This port
/// does the same via FFI `chmod(2)` (one native call per file — no
/// subprocesses), creates symlinks with `dart:io Link` and hardlinks with FFI
/// `link(2)` (byte-copy fallback, since Android often denies link(2) even
/// inside filesDir). PAX/GNU metadata records are skipped (names in our
/// rootfs are plain ustar), and device nodes/fifos are skipped: Android apps
/// cannot create them and /dev is bind-mounted by proot anyway.
library;

import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

class TarExtractor {
  TarExtractor._();

  /// Extracts a gzipped tar into [dest] preserving directories, symlinks,
  /// hardlinks and permission bits. Digest verification is the caller's job
  /// (the installer verifies SHA-256 before extracting, mirroring
  /// RootfsInstaller.kt).
  ///
  /// [onProgress] receives the cumulative uncompressed bytes written (same
  /// semantics as the Kotlin `TarExtractor.extract(..., onProgress)`).
  static Future<void> extractTarGz(
    File tarGz,
    Directory dest, {
    void Function(int writtenBytes)? onProgress,
  }) async {
    final Stream<List<int>> gunzipped = tarGz
        .openRead()
        .transform(gzip.decoder);
    await extractStream(gunzipped, dest, onProgress: onProgress);
  }

  /// Extracts an already-decompressed tar byte stream into [dest].
  static Future<void> extractStream(
    Stream<List<int>> tarBytes,
    Directory dest, {
    void Function(int writtenBytes)? onProgress,
  }) async {
    await dest.create(recursive: true);
    final _BlockReader reader = _BlockReader(tarBytes);
    final _NativePosix posix = _NativePosix();
    int written = 0;

    try {
      while (true) {
        final Uint8List? header = await reader.readBlock();
        if (header == null || _isZeroBlock(header)) break;

        final String name = _ascii(header, 0, 100);
        final String prefix = _ascii(header, 345, 155);
        final String entryName = prefix.isEmpty ? name : '$prefix/$name';
        final int size = _octal(header, 124, 12);
        final int mode = _octal(header, 100, 8);
        final int type = header[156];
        final String link = _ascii(header, 157, 100);
        final String? rel = _safeRel(entryName);
        // Path traversal guard (Kotlin safeResolve): unsafe names are skipped.
        if (rel == null) {
          await reader.skip(size + _padding(size));
          continue;
        }
        final String target = '${dest.path}/$rel';

        switch (type) {
          case 0x35: // '5' directory
            await Directory(target).create(recursive: true);
            break;
          case 0x32: // '2' symbolic link
            await _createSymlink(target, link);
            break;
          case 0x31: // '1' hard link
            await _createHardlink(dest, target, link, posix);
            break;
          case 0x78: // 'x' PAX extended header
          case 0x67: // 'g' PAX global header
          case 0x4c: // 'L' GNU long name
          case 0x4b: // 'K' GNU long link
            // Metadata records carry `size` bytes that must be consumed
            // (Kotlin parity: 'x', 'g', 'L', 'K' -> skip(input, size)).
            await reader.skip(size);
            break;
          // Android apps cannot create device nodes/fifos. /dev is
          // bind-mounted from the host by proot anyway — just skip them.
          case 0x33: // '3' char device
          case 0x34: // '4' block device
          case 0x36: // '6' fifo
            await reader.skip(size);
            break;
          default:
            await _writeRegularFile(
              reader,
              target,
              size,
              mode,
              posix,
            );
            break;
        }

        written += size;
        if (onProgress != null) onProgress(written);
        await reader.skip(_padding(size));
      }
    } finally {
      posix.dispose();
    }
  }

  static int _padding(int size) =>
      (_tarBlockSize - (size % _tarBlockSize)) % _tarBlockSize;

  static bool _isZeroBlock(Uint8List block) {
    for (final int b in block) {
      if (b != 0) return false;
    }
    return true;
  }

  static String _ascii(Uint8List header, int off, int len) {
    int end = off;
    while (end < off + len && header[end] != 0) {
      end++;
    }
    // Dart's String.fromCharCodes takes ABSOLUTE (start, end) indices —
    // unlike the Java/Kotlin String(bytes, offset, length) constructor the
    // Kotlin original uses. Passing `end - off` (a length) made every
    // header parse throw RangeError on the prefix field.
    return String.fromCharCodes(header, off, end);
  }

  static int _octal(Uint8List header, int off, int len) {
    int value = 0;
    for (int i = off; i < off + len; i++) {
      final int c = header[i];
      if (c == 0 || c == 32) break;
      if (c >= 48 && c <= 55) {
        value = value * 8 + (c - 48);
      }
    }
    return value;
  }

  /// Textual path normalisation (Kotlin `safeResolve`): strips `./` and `/`
  /// prefixes, collapses `.`/`..` segments and rejects anything that would
  /// leave [dest]. Returns a normalized relative path or null when unsafe.
  static String? _safeRel(String name) {
    String clean = name;
    while (clean.startsWith('./')) {
      clean = clean.substring(2);
    }
    if (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    final List<String> out = <String>[];
    for (final String seg in clean.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        if (out.isEmpty) return null;
        out.removeLast();
      } else {
        out.add(seg);
      }
    }
    if (out.isEmpty) return null;
    return out.join('/');
  }

  static Future<void> _createSymlink(String target, String link) async {
    await Directory(File(target).parent.path).create(recursive: true);
    // A retried download/extract may have left a partial entry — Kotlin does
    // `if (it.exists()) it.delete()` before Os.symlink.
    try {
      _deleteAny(target);
    } catch (_) {}
    try {
      await Link(target).create(link);
    } catch (_) {
      // Same failure mode as the Kotlin app: a refused symlink must not
      // abort the whole extraction.
    }
  }

  static Future<void> _createHardlink(
    Directory dest,
    String target,
    String link,
    _NativePosix posix,
  ) async {
    await Directory(File(target).parent.path).create(recursive: true);
    final String? originRel = _safeRel(link);
    final String origin = originRel == null ? '' : '${dest.path}/$originRel';
    if (origin.isEmpty || origin == target) return;
    // Android's sandbox often denies link(2) even inside filesDir. Fall back
    // to a byte copy so files such as /usr/bin/perl are not silently missing.
    if (posix.link(origin, target)) return;
    final File source = File(origin);
    if (source.existsSync()) {
      try {
        await source.copy(target);
      } catch (_) {}
    }
  }

  static Future<void> _writeRegularFile(
    _BlockReader reader,
    String target,
    int size,
    int mode,
    _NativePosix posix,
  ) async {
    // Kotlin parity: if the path is already a directory, skip the content.
    final FileSystemEntityType existing = FileSystemEntity.typeSync(
      target,
      followLinks: false,
    );
    if (existing == FileSystemEntityType.directory) {
      await reader.skip(size);
      return;
    }
    await Directory(File(target).parent.path).create(recursive: true);
    try {
      _deleteAny(target);
    } catch (_) {}
    final RandomAccessFile out = await File(target).open(
      mode: FileMode.write,
    );
    try {
      int remaining = size;
      while (remaining > 0) {
        final int take = remaining > 64 * 1024 ? 64 * 1024 : remaining;
        final Uint8List? chunk = await reader.readBytes(take);
        if (chunk == null) break; // truncated archive; caller verified digest
        await out.writeFrom(chunk);
        remaining -= take;
      }
    } finally {
      await out.close();
    }
    // THE critical line the Dart port was missing: restore the tar's mode
    // bits (Kotlin `Os.chmod(target.path, mode)`).
    posix.chmod(target, mode);
  }

  /// Deletes whatever entity sits at [path] (file or link; non-recursive for
  /// directories, mirroring Kotlin's `File.delete()`).
  static void _deleteAny(String path) {
    final FileSystemEntityType type = FileSystemEntity.typeSync(
      path,
      followLinks: false,
    );
    switch (type) {
      case FileSystemEntityType.link:
        Link(path).deleteSync();
      case FileSystemEntityType.file:
        File(path).deleteSync();
      case FileSystemEntityType.directory:
        Directory(path).deleteSync(); // fails on non-empty → caller catches
      default:
        break;
    }
  }
}

/// Tar record size — POSIX ustar blocks are always 512 bytes. Library-level
/// so both the extractor and the block reader share one constant.
const int _tarBlockSize = 512;

/// Pulls 512-byte blocks (and arbitrary ranges) from a push byte stream.
class _BlockReader {
  _BlockReader(Stream<List<int>> chunks)
      : _it = StreamIterator<List<int>>(chunks);

  final StreamIterator<List<int>> _it;
  final List<int> _buf = <int>[];
  int _pos = 0;

  Future<bool> _fill(int need) async {
    while (_buf.length - _pos < need) {
      if (!await _it.moveNext()) return false;
      final List<int> chunk = _it.current;
      if (chunk.isNotEmpty) _buf.addAll(chunk);
    }
    return true;
  }

  void _compact() {
    if (_pos > 1 << 20) {
      _buf.removeRange(0, _pos);
      _pos = 0;
    }
  }

  /// Next 512-byte block, or null when the stream ended cleanly.
  Future<Uint8List?> readBlock() async {
    if (!await _fill(_tarBlockSize)) return null;
    final Uint8List out = Uint8List.fromList(
      _buf.sublist(_pos, _pos + _tarBlockSize),
    );
    _pos += _tarBlockSize;
    _compact();
    return out;
  }

  /// Exactly [n] bytes, or null when the stream ended early.
  Future<Uint8List?> readBytes(int n) async {
    if (!await _fill(n)) return null;
    final Uint8List out = Uint8List.fromList(_buf.sublist(_pos, _pos + n));
    _pos += n;
    _compact();
    return out;
  }

  Future<void> skip(int n) async {
    int remaining = n;
    while (remaining > 0) {
      final int buffered = _buf.length - _pos;
      if (buffered > 0) {
        final int take = buffered < remaining ? buffered : remaining;
        _pos += take;
        remaining -= take;
        _compact();
        continue;
      }
      final int take = remaining > 64 * 1024 ? 64 * 1024 : remaining;
      if (!await _fill(take)) return;
    }
  }
}

/// Direct libc calls (bionic on Android, glibc on desktop) so permissions are
/// restored at native speed instead of one `Process.run('chmod')` per file
/// (~100k files in the rootfs make subprocesses impossible).
class _NativePosix {
  _NativePosix() {
    try {
      final ffi.DynamicLibrary lib = ffi.DynamicLibrary.process();
      _chmodFn = lib
          .lookup<ffi.NativeFunction<_ChmodNative>>('chmod')
          .asFunction<_ChmodDart>();
      _linkFn = lib
          .lookup<ffi.NativeFunction<_LinkNative>>('link')
          .asFunction<_LinkDart>();
      _ok = true;
    } catch (_) {
      // No FFI (unlikely on Android/desktop): fall back to a chmod subprocess.
      _ok = false;
    }
  }

  bool _ok = false;
  _ChmodDart? _chmodFn;
  _LinkDart? _linkFn;

  void dispose() {
    // Pointers are allocated per call and freed there; nothing to release.
  }

  /// Restores the octal mode from the tar header. Non-fatal on failure
  /// (Kotlin `runCatching { Os.chmod(...) }` parity).
  void chmod(String path, int mode) {
    if (mode <= 0) return;
    if (_ok) {
      final ffi.Pointer<Utf8> p = path.toNativeUtf8();
      try {
        _chmodFn!(p, mode & 4095); // 4095 == 0o7777
      } catch (_) {}
      malloc.free(p);
      return;
    }
    _chmodViaSubprocess(path, mode);
  }

  /// link(2) with a bool result; false means "use the byte-copy fallback".
  bool link(String oldPath, String newPath) {
    if (!_ok) return false;
    final ffi.Pointer<Utf8> a = oldPath.toNativeUtf8();
    final ffi.Pointer<Utf8> b = newPath.toNativeUtf8();
    try {
      return _linkFn!(a, b) == 0;
    } catch (_) {
      return false;
    } finally {
      malloc.free(a);
      malloc.free(b);
    }
  }

  /// Slow fallback used only when FFI is unavailable (never on Android —
  /// bionic always exports chmod). One subprocess per file is unacceptable
  /// for the whole rootfs, but this path only ever repairs a handful of
  /// files before the next full extraction succeeds.
  void _chmodViaSubprocess(String path, int mode) {
    try {
      Process.run('chmod', <String>[
        mode.toRadixString(8),
        path,
      ]).then((_) {}, onError: (_) {});
    } catch (_) {}
  }
}

typedef _ChmodNative = ffi.Int32 Function(
  ffi.Pointer<Utf8>,
  ffi.Uint32,
);
typedef _ChmodDart = int Function(ffi.Pointer<Utf8>, int);
typedef _LinkNative = ffi.Int32 Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
);
typedef _LinkDart = int Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
);
