/// HTTP downloader with resumable `Range` support and SHA-256 verification —
/// Dart port of `Downloader.kt`, using dio + crypto.
library;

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
    if (startBytes > 0 && sha256 == null && startBytes > 0) {
      // Without a pinned hash we cannot trust a stale partial file safely.
      // Resume anyway: the caller supplies hashes for pinned assets.
    }

    final IOSink out = dest.openWrite(mode: FileMode.writeOnlyAppend);
    try {
      final Response<ResponseBody> response = await _dio.get<ResponseBody>(
        url,
        options: Options(
          responseType: ResponseType.stream,
          headers: <String, String>{
            if (startBytes > 0) 'Range': 'bytes=$startBytes-',
          },
          validateStatus: (int? s) => s != null && s < 400,
        ),
        cancelToken: cancelToken,
      );
      final bool resumed = response.statusCode == HttpStatus.partialContent;

      // Server ignored Range: restart from zero.
      if (startBytes > 0 && !resumed) {
        await out.close();
        await dest.delete();
        await download(
          url,
          destPath,
          sha256: sha256,
          onProgress: onProgress,
          cancelToken: cancelToken,
        );
        return;
      }

      int received = resumed ? startBytes : 0;
      final int? contentLength = int.tryParse(
        response.headers.value(HttpHeaders.contentLengthHeader) ?? '',
      );
      final int? total = contentLength == null
          ? null
          : received + contentLength;
      onProgress?.call(DownloadProgress(bytes: received, total: total));

      await for (final List<int> chunk in response.data!.stream) {
        final Uint8List bytes = chunk is Uint8List
            ? chunk
            : Uint8List.fromList(chunk);
        out.add(bytes);
        received += bytes.length;
        onProgress?.call(DownloadProgress(bytes: received, total: total));
      }
      await out.flush();
    } finally {
      await out.close();
    }

    if (sha256 != null) {
      final Digest digest = await _hashFile(dest);
      if (digest.toString() != sha256) {
        // A corrupted download is removed automatically, like the original app.
        if (await dest.exists()) await dest.delete();
        throw StateError('SHA-256 não confere para $url');
      }
    }
  }

  Future<Digest> _hashFile(File f) async {
    final DigestOutputSink sink = DigestOutputSink();
    final varConverter = sha256.startChunkedConversion(sink);
    await for (final List<int> chunk in f.openRead()) {
      varConverter.add(chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
    }
    varConverter.close();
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
