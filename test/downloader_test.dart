/// Downloader regression tests for the SHA-256 resume bug:
///  - a 206 answered from the WRONG offset must NOT be appended (the bug that
///    corrupted archives and produced "SHA-256 não confere");
///  - a 206 answered from the correct offset resumes;
///  - a truncated download is detected as incomplete;
///  - HTTP 416 verifies the already-complete local file.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opencodex/core/runtime/downloader.dart';

void main() {
  late HttpServer server;
  late Directory tmp;
  late Uint8List payload;
  late String payloadSha;
  late String base;

  setUpAll(() async {
    payload = Uint8List.fromList(
      List<int>.generate(512 * 1024, (int i) => i % 251),
    );
    payloadSha = sha256.convert(payload).toString();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((HttpRequest req) async {
      final String? range = req.headers.value('range');
      if (req.uri.path == '/416') {
        req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        await req.response.close();
        return;
      }
      if (range == null) {
        req.response.statusCode = 200;
        req.response.contentLength = payload.length;
        await req.response.addStream(Stream.value(payload));
        await req.response.close();
        return;
      }
      final RegExpMatch? m = RegExp(r'bytes=(\d+)-').firstMatch(range);
      final int start = int.parse(m!.group(1)!);

      // `/wrong` simulates a CDN bug: answers 206 from byte 0 no matter what
      // offset the client asked for (the exact corruption scenario).
      final Uint8List body = req.uri.path == '/wrong'
          ? payload
          : Uint8List.sublistView(payload, start);
      final int rangeStart = req.uri.path == '/wrong' ? 0 : start;
      req.response.statusCode = 206;
      req.response.headers.set(
        'content-range',
        'bytes $rangeStart-${rangeStart + body.length - 1}/${payload.length}',
      );
      req.response.contentLength = body.length;
      await req.response.addStream(Stream.value(body));
      await req.response.close();
    });
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('oc_downloader_test');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  Downloader newDownloader({int? keepBytes}) {
    final Dio dio = Dio(BaseOptions(baseUrl: base));
    if (keepBytes != null) {
      dio.interceptors.add(_SliceInterceptor(keepBytes));
    }
    return Downloader(dio: dio);
  }

  test('206 from the WRONG offset truncates and restarts from zero', () async {
    final String path = '${tmp.path}/wrong.bin';
    final File f = File(path);
    await f.writeAsBytes(payload.sublist(0, 100000)); // stale partial

    await newDownloader().download('/wrong', path, sha256: payloadSha);

    expect(f.existsSync(), isTrue);
    expect(f.lengthSync(), payload.length);
    expect(sha256.convert(await f.readAsBytes()).toString(), payloadSha);
  });

  test('206 from the correct offset resumes and the file is valid', () async {
    final String path = '${tmp.path}/resume.bin';
    final File f = File(path);
    await f.writeAsBytes(payload.sublist(0, 200000));

    int? firstReported;
    await newDownloader().download(
      '/resume',
      path,
      sha256: payloadSha,
      onProgress: (DownloadProgress p) {
        firstReported ??= p.bytes;
      },
    );

    expect(firstReported, 200000, reason: 'progress must start at the offset');
    expect(f.lengthSync(), payload.length);
    expect(sha256.convert(await f.readAsBytes()).toString(), payloadSha);
  });

  test('truncated download throws IncompleteDownloadException and cleans up', () async {
    final String path = '${tmp.path}/trunc.bin';
    final File f = File(path);
    // Network drops mid-stream but the stream closes cleanly: the completeness
    // check must catch the short read and remove the partial file.
    await expectLater(
      newDownloader(keepBytes: payload.length ~/ 2).download('/plain', path),
      throwsA(isA<IncompleteDownloadException>()),
    );
    expect(f.existsSync(), isFalse, reason: 'partial file must be removed');
  });

  test(
    'HTTP 416 verifies the complete local file instead of failing',
    () async {
      final String path = '${tmp.path}/done.bin';
      final File f = File(path);
      await f.writeAsBytes(payload);

      await newDownloader().download('/416', path, sha256: payloadSha);

      expect(f.existsSync(), isTrue);
    },
  );

  test(
    'SHA mismatch deletes the corrupted file and reports expected/actual',
    () async {
      final String path = '${tmp.path}/bad.bin';
      final File f = File(path);
      await expectLater(
        newDownloader().download(
          '/plain',
          path,
          sha256: payloadSha.substring(2),
        ),
        throwsA(isA<Sha256MismatchException>()),
      );
      expect(f.existsSync(), isFalse, reason: 'corrupted file must be removed');
    },
  );
}

/// Cuts the response body after [keepBytes] while keeping the declared
/// content-length — simulates a connection that drops mid-transfer.
class _SliceInterceptor extends Interceptor {
  _SliceInterceptor(this.keepBytes);
  final int keepBytes;

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (response.data is ResponseBody) {
      final ResponseBody body = response.data as ResponseBody;
      int seen = 0;
      final Stream<Uint8List> sliced = body.stream
          .transform(
            StreamTransformer<Uint8List, Uint8List>.fromHandlers(
              handleData: (Uint8List data, EventSink<Uint8List> sink) {
                if (seen >= keepBytes) {
                  sink.close();
                  return;
                }
                final int take = (keepBytes - seen).clamp(0, data.length);
                sink.add(Uint8List.sublistView(data, 0, take));
                seen += take;
                if (seen >= keepBytes) sink.close();
              },
            ),
          )
          .cast<Uint8List>();
      response.data = ResponseBody(
        sliced,
        body.statusCode,
        headers: body.headers,
      );
    }
    handler.next(response);
  }
}
