/// HTTP downloader with resumable `Range` support and SHA-256 verification —
/// Dart port of `Downloader.kt` (including the Content-Range guard the
/// original added after observing corrupted resumes).
///
/// Resume safety rules (mirroring Downloader.kt):
///  1. A 206 response MUST carry a `Content-Range` whose start offset equals
///     the bytes we already have. Some CDNs answer 206 from byte 0; appending
///     that body would corrupt the archive and the hash check would fail much
///     later with "SHA-256 não confere". When the offset mismatches we
///     truncate and restart from zero.
///  2. HTTP 416 (Range Not Satisfiable) means the local file is already
///     complete — the caller verifies its hash instead of failing.
///  3. A stream that ends before `Content-Length` is an incomplete download:
///     the partial file is deleted and an IOException is thrown (a later
///     retry starts from a clean state or resumes from a correct prefix).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

class DownloadProgress {
  DownloadProgress({required this.bytes, required this.total});
  final int bytes;
  final int? total;
  double get fraction => total != null && total! > 0 ? bytes / total! : 0;
}

/// Thrown when the completed file does not match the expected digest. The
/// corrupted archive is deleted before this is thrown so a retry starts clean.
class Sha256MismatchException implements Exception {
  Sha256MismatchException(this.url, this.expected, this.actual);
  final String url;
  final String expected;
  final String actual;

  @override
  String toString() =>
      'SHA-256 não confere para $url (esperado ${expected.substring(0, expected.length.clamp(0, 12))}…, '
      'recebido ${actual.substring(0, actual.length.clamp(0, 12))}…) — arquivo corrompido foi removido';
}

/// Thrown when the server closed the stream before sending every byte.
class IncompleteDownloadException implements Exception {
  IncompleteDownloadException(this.url, this.received, this.total);
  final String url;
  final int received;
  final int total;

  @override
  String toString() =>
      'Download incompleto de $url ($received de $total bytes) — tente novamente';
}

class Downloader {
  Downloader({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  /// Downloads [url] into [destPath], resuming an existing partial file when
  /// the server honors `Range`. Verifies [sha256] when provided.
  Future<void> download(
    String url,
    String destPath, {
    String? sha256,
    void Function(DownloadProgress p)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final File dest = File(destPath);
    await dest.parent.create(recursive: true);

    final int startBytes = await dest.exists() ? await dest.length() : 0;

    final Response<ResponseBody> response = await _dio.get<ResponseBody>(
      url,
      options: Options(
        responseType: ResponseType.stream,
        headers: <String, String>{
          if (startBytes > 0) 'Range': 'bytes=$startBytes-',
        },
        validateStatus: (int? s) => s != null && s < 500,
      ),
      cancelToken: cancelToken,
    );

    // 416: we already hold the whole file (previous run finished writing but
    // was killed before verifying). Nothing to fetch — verify below.
    if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
      if (sha256 != null) {
        await _verify(dest, url, sha256);
      }
      return;
    }

    if ((response.statusCode ?? 0) >= 400) {
      throw StateError('HTTP ${response.statusCode} ao baixar $url');
    }

    bool resumed = response.statusCode == HttpStatus.partialContent;

    // GUARD (the SHA-256 bug): a 206 must be accompanied by the offset we
    // asked for. If the CDN answers 206 from byte 0 (or any other offset),
    // appending the body would corrupt the archive. Restart from zero.
    if (resumed && startBytes > 0) {
      final int? rangeStart = _parseContentRangeStart(
        response.headers.value(HttpHeaders.contentRangeHeader),
      );
      if (rangeStart == null || rangeStart != startBytes) {
        resumed = false;
      }
    }

    if (startBytes > 0 && !resumed) {
      // Server ignored Range (or lied about it): truncate and start over.
      final IOSink truncate = dest.openWrite(mode: FileMode.write);
      await truncate.close();
    }

    final IOSink out = dest.openWrite(
      mode: resumed ? FileMode.writeOnlyAppend : FileMode.write,
    );
    try {
      final int? contentLength = int.tryParse(
        response.headers.value(HttpHeaders.contentLengthHeader) ?? '',
      );
      final int total = resumed
          ? startBytes + (contentLength ?? 0)
          : (contentLength ?? 0);
      int received = resumed ? startBytes : 0;
      onProgress?.call(
        DownloadProgress(bytes: received, total: total > 0 ? total : null),
      );

      await for (final List<int> chunk in response.data!.stream) {
        final Uint8List bytes = chunk is Uint8List
            ? chunk
            : Uint8List.fromList(chunk);
        out.add(bytes);
        received += bytes.length;
        onProgress?.call(
          DownloadProgress(bytes: received, total: total > 0 ? total : null),
        );
      }
      await out.flush();

      // Completeness check (Downloader.kt: `if (total > 0 && read != total)`).
      if (total > 0 && received != total) {
        await out.close();
        if (await dest.exists()) await dest.delete();
        throw IncompleteDownloadException(url, received, total);
      }
    } finally {
      await out.close();
    }

    if (sha256 != null) {
      await _verify(dest, url, sha256);
    }
  }

  /// Verifies [dest] against [sha256], deleting the corrupted file first so a
  /// retry begins from a clean state (same behavior as the original app).
  Future<void> _verify(File dest, String url, String sha256) async {
    final Digest digest = await hashFile(dest);
    if (digest.toString() != sha256.toLowerCase()) {
      if (await dest.exists()) await dest.delete();
      throw Sha256MismatchException(url, sha256, digest.toString());
    }
  }

  static int? _parseContentRangeStart(String? header) {
    if (header == null) return null;
    final RegExpMatch? m = RegExp(r'bytes\s+(\d+)-')
        .firstMatch(header.toLowerCase());
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  static Future<Digest> hashFile(File f) async {
    final DigestOutputSink sink = DigestOutputSink();
    final ByteConversionSink converter = sha256.startChunkedConversion(sink);
    await for (final List<int> chunk in f.openRead()) {
      converter.add(chunk);
    }
    converter.close();
    return sink.digest ?? Digest(<int>[]);
  }

  /// Fetches a small text file (e.g. sidecar `.sha256`).
  Future<String> fetchText(String url) async {
    final Response<String> r = await _dio.get<String>(url);
    return r.data ?? '';
  }
}

/// Sink that stores the final [Digest] of a chunked conversion.
class DigestOutputSink implements Sink<Digest> {
  Digest? digest;

  @override
  void add(Digest data) => digest = data;

  @override
  void close() {}
}
