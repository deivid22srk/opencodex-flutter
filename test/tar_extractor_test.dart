/// TarExtractor regression tests for the `'/usr/bin/env' is not executable`
/// bug: `package:archive`'s extractFileToDisk never applies the tar mode
/// bits, so every file of the Debian rootfs landed non-executable and proot
/// refused its first guest command. The ported extractor must restore:
///  - permission bits (chmod per file, Kotlin `Os.chmod` parity);
///  - symlinks (including absolute targets — TLS cert store);
///  - hardlinks (link(2) with byte-copy fallback);
///  - traversal-safety (entries with `..` are skipped).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:opencodex/core/runtime/tar_extractor.dart';

/// Builds a ustar header block (100-byte name, no prefix).
Uint8List _header(
  String name,
  int mode,
  int size,
  String type, {
  String link = '',
}) {
  final Uint8List b = Uint8List(512);
  void put(int off, String s) {
    final List<int> bytes = ascii.encode(s);
    b.setRange(off, off + bytes.length, bytes);
  }

  put(0, name);
  put(100, '${mode.toRadixString(8).padLeft(7, '0')}\u0000');
  put(108, '0000000\u0000'); // uid
  put(116, '0000000\u0000'); // gid
  put(124, '${size.toRadixString(8).padLeft(11, '0')}\u0000');
  put(136, '00000000000'); // mtime
  put(148, '        '); // checksum placeholder
  b[156] = type.codeUnitAt(0);
  put(157, link);
  put(257, 'ustar\u0000');
  put(263, '00');
  int sum = 0;
  for (final int v in b) {
    sum += v;
  }
  put(148, '${sum.toRadixString(8).padLeft(6, '0')}\u0000 ');
  return b;
}

/// Serializes entries (name, mode, size, type, link, content) into tar bytes.
Uint8List _tarBytes(List<Map<String, Object>> entries) {
  final BytesBuilder out = BytesBuilder();
  for (final Map<String, Object> e in entries) {
    final String name = e['name'] as String;
    final int mode = e['mode'] as int;
    final String type = e['type'] as String;
    final String link = (e['link'] as String?) ?? '';
    final List<int> content = (e['content'] as List<int>?) ?? const <int>[];
    final int size = content.length;
    out.add(_header(name, mode, size, type, link: link));
    out.add(content);
    final int pad = (512 - (size % 512)) % 512;
    if (pad > 0) out.add(Uint8List(pad));
  }
  out.add(Uint8List(1024)); // end-of-archive
  return out.toBytes();
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('oc-tar-test');
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  test('restores permission bits from the tar headers', () async {
    final File archive = File('${tmp.path}/root.tar.gz');
    await archive.writeAsBytes(
      gzip.encode(
        _tarBytes(<Map<String, Object>>[
          <String, Object>{'name': 'usr', 'mode': 493, 'type': '5'},
          <String, Object>{'name': 'usr/bin', 'mode': 493, 'type': '5'},
          <String, Object>{
            'name': 'usr/bin/env',
            'mode': 493,
            'type': '0',
            'content': ascii.encode('#!/bin/sh\n'),
          },
          <String, Object>{
            'name': 'usr/bin/data.bin',
            'mode': 420,
            'type': '0',
            'content': ascii.encode('plain'),
          },
        ]),
      ),
    );

    final Directory dest = Directory('${tmp.path}/rootfs');
    await TarExtractor.extractTarGz(archive, dest);

    final FileStat env = FileStat.statSync('${dest.path}/usr/bin/env');
    expect(env.type, FileSystemEntityType.file);
    // THE bug: mode must be 0755 (493), not the default 600/666.
    expect(env.mode & 511, 493);

    final FileStat data = FileStat.statSync('${dest.path}/usr/bin/data.bin');
    expect(data.mode & 511, 420);
  });

  test('creates absolute symlinks (TLS cert store layer)', () async {
    final File archive = File('${tmp.path}/root.tar.gz');
    await archive.writeAsBytes(
      gzip.encode(
        _tarBytes(<Map<String, Object>>[
          <String, Object>{'name': 'etc', 'mode': 493, 'type': '5'},
          <String, Object>{'name': 'etc/ssl', 'mode': 493, 'type': '5'},
          <String, Object>{'name': 'etc/ssl/certs', 'mode': 493, 'type': '5'},
          <String, Object>{'name': 'usr', 'mode': 493, 'type': '5'},
          <String, Object>{'name': 'usr/lib', 'mode': 493, 'type': '5'},
          <String, Object>{'name': 'usr/lib/ssl', 'mode': 493, 'type': '5'},
          <String, Object>{
            'name': 'usr/lib/ssl/certs',
            'mode': 511,
            'type': '2',
            'link': '/etc/ssl/certs',
          },
          <String, Object>{
            'name': 'var/run',
            'mode': 511,
            'type': '2',
            'link': '/run',
          },
        ]),
      ),
    );

    final Directory dest = Directory('${tmp.path}/rootfs');
    await TarExtractor.extractTarGz(archive, dest);

    final Link link = Link('${dest.path}/usr/lib/ssl/certs');
    expect(link.existsSync(), isTrue);
    expect(link.targetSync(), '/etc/ssl/certs');
  });

  test('resolves hardlinks by byte copy when link(2) fails', () async {
    final File archive = File('${tmp.path}/root.tar.gz');
    await archive.writeAsBytes(
      gzip.encode(
        _tarBytes(<Map<String, Object>>[
          <String, Object>{'name': 'usr', 'mode': 493, 'type': '5'},
          <String, Object>{'name': 'usr/bin', 'mode': 493, 'type': '5'},
          <String, Object>{
            'name': 'usr/bin/perl5.40.1',
            'mode': 493,
            'type': '0',
            'content': ascii.encode('perl'),
          },
          <String, Object>{
            'name': 'usr/bin/perl',
            'mode': 493,
            'type': '1',
            'link': 'usr/bin/perl5.40.1',
          },
        ]),
      ),
    );

    final Directory dest = Directory('${tmp.path}/rootfs');
    await TarExtractor.extractTarGz(archive, dest);

    final File perl = File('${dest.path}/usr/bin/perl');
    expect(perl.existsSync(), isTrue);
    expect(perl.lengthSync(), 4);
    expect(FileStat.statSync(perl.path).mode & 511, 493);
  });

  test('skips path traversal entries instead of writing outside', () async {
    final File archive = File('${tmp.path}/root.tar.gz');
    await archive.writeAsBytes(
      gzip.encode(
        _tarBytes(<Map<String, Object>>[
          <String, Object>{
            'name': '../evil.txt',
            'mode': 420,
            'type': '0',
            'content': ascii.encode('nope'),
          },
          <String, Object>{
            'name': 'ok.txt',
            'mode': 420,
            'type': '0',
            'content': ascii.encode('yes'),
          },
        ]),
      ),
    );

    final Directory dest = Directory('${tmp.path}/rootfs');
    await TarExtractor.extractTarGz(archive, dest);

    expect(File('${tmp.path}/evil.txt').existsSync(), isFalse);
    expect(File('${dest.path}/ok.txt').existsSync(), isTrue);
  });

  test('reports cumulative written bytes via onProgress', () async {
    final File archive = File('${tmp.path}/root.tar.gz');
    await archive.writeAsBytes(
      gzip.encode(
        _tarBytes(<Map<String, Object>>[
          <String, Object>{
            'name': 'a.bin',
            'mode': 420,
            'type': '0',
            'content': Uint8List(1024),
          },
        ]),
      ),
    );

    final Directory dest = Directory('${tmp.path}/rootfs');
    int last = 0;
    await TarExtractor.extractTarGz(
      archive,
      dest,
      onProgress: (int w) {
        last = w;
      },
    );
    expect(last, 1024);
  });

  test('overlay extract over an existing rootfs keeps extra files', () async {
    final File archive = File('${tmp.path}/root.tar.gz');
    await archive.writeAsBytes(
      gzip.encode(
        _tarBytes(<Map<String, Object>>[
          <String, Object>{'name': 'usr/bin', 'mode': 493, 'type': '5'},
          <String, Object>{
            'name': 'usr/bin/env',
            'mode': 493,
            'type': '0',
            'content': ascii.encode('env'),
          },
        ]),
      ),
    );

    final Directory dest = Directory('${tmp.path}/rootfs');
    // First pass: broken-install simulation — extra user state (config).
    Directory('${dest.path}/root/.codex').createSync(recursive: true);
    await File('${dest.path}/root/.codex/auth.json')
        .writeAsString('{"token":"keep"}');
    await TarExtractor.extractTarGz(archive, dest);

    expect(File('${dest.path}/root/.codex/auth.json').existsSync(), isTrue);
    expect(FileStat.statSync('${dest.path}/usr/bin/env').mode & 511, 493);
  });
}
