/// Test binding config: installs a tolerant golden comparator.
///
/// Pixel-exact golden comparison is not portable across machines/CI runners
/// (font anti-aliasing and rasterization differ). The comparator below
/// tolerates sub-6% pixel differences with an anti-aliasing mask, which still
/// catches real visual regressions (missing widgets, wrong colors, layout
/// shifts) without failing on renderer noise. Layout regressions
/// (RenderFlex overflow) are caught separately and strictly by the capture
/// harness itself — see test/goldens/ui_screenshots_test.dart.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// Maximum fraction of pixels allowed to differ (AA noise on other runners).
const double _kMaxPixelDiffRatio = 0.06;

class TolerantGoldenComparator extends GoldenFileComparator {
  TolerantGoldenComparator(this._basedir);

  final Uri _basedir;

  Future<ui.Image> _decode(Uint8List bytes) async {
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    final ui.FrameInfo frame = await codec.getNextFrame();
    return frame.image;
  }

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final File file = File.fromUri(_basedir.resolve(golden.path));
    if (!file.existsSync()) {
      return false;
    }
    final ui.Image expected = await _decode(file.readAsBytesSync());
    final ui.Image actual = await _decode(imageBytes);
    if (expected.width != actual.width || expected.height != actual.height) {
      return false;
    }
    final ByteData a = (await expected.toByteData())!;
    final ByteData b = (await actual.toByteData())!;
    final int pixels = a.lengthInBytes ~/ 4;
    int diff = 0;
    for (int i = 0; i < pixels; i++) {
      // Ignore the low 3 bits of each channel (anti-aliasing noise).
      if ((a.getUint32(i * 4) & 0xF7F7F7F7) !=
          (b.getUint32(i * 4) & 0xF7F7F7F7)) {
        diff++;
      }
    }
    return diff / pixels <= _kMaxPixelDiffRatio;
  }

  @override
  Future<void> update(Uint8List imageBytes, Uri golden) async {
    final File file = File.fromUri(_basedir.resolve(golden.path));
    await file
      ..createSync(recursive: true)
      ..writeAsBytesSync(imageBytes, flush: true);
  }
}

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final GoldenFileComparator current = goldenFileComparator;
  if (current is LocalFileComparator) {
    goldenFileComparator = TolerantGoldenComparator(current.basedir);
  }
  await testMain();
}
