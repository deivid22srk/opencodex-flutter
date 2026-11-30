/// Pure RFB protocol tests: byte-level message builders and rectangle
/// decoders. No sockets and no Flutter binding are needed.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/x11/rfb_protocol.dart';

void main() {
  group('message builders', () {
    test('version handshake is exactly 12 bytes', () {
      final Uint8List bytes = buildVersionHandshake();
      expect(bytes.length, 12);
      expect(String.fromCharCodes(bytes), 'RFB 003.008\n');
      expect(() => buildVersionHandshake('RFB bad'), throwsArgumentError);
    });

    test('SetPixelFormat encodes the X11 BGRX 32bpp layout', () {
      final Uint8List bytes = buildSetPixelFormat(PixelFormat.x11Bgrx32);
      expect(bytes.length, 20);
      expect(bytes[0], 0); // msg-type
      expect(bytes.sublist(1, 4), <int>[0, 0, 0]); // padding
      expect(bytes[4], 32); // bpp
      expect(bytes[5], 24); // depth
      expect(bytes[6], 0); // little endian
      expect(bytes[7], 1); // true colour
      // PixelFormat starts at byte 4: 4x uint16 maxima (bytes 8..13),
      // then the three shifts at bytes 14..16.
      expect(bytes[14], 16); // red shift
      expect(bytes[15], 8); // green shift
      expect(bytes[16], 0); // blue shift
      expect(PixelFormat.fromBytes(bytes.sublist(4)), PixelFormat.x11Bgrx32);
    });

    test(
      'SetEncodings uses signed big-endian int32 (negative pseudo-codes)',
      () {
        final Uint8List bytes = buildSetEncodings(RfbEncoding.requested);
        final ByteData data = ByteData.view(bytes.buffer);
        expect(bytes[0], 2);
        expect(data.getUint16(2, Endian.big), RfbEncoding.requested.length);
        expect(data.getInt32(4, Endian.big), 0);
        expect(data.getInt32(8, Endian.big), 1);
        expect(data.getInt32(12, Endian.big), -223);
      },
    );

    test('FramebufferUpdateRequest marks incremental updates', () {
      final Uint8List full = buildFramebufferUpdateRequest(
        incremental: false,
        x: 0,
        y: 0,
        width: 1280,
        height: 720,
      );
      final Uint8List incremental = buildFramebufferUpdateRequest(
        incremental: true,
        x: 10,
        y: 20,
        width: 30,
        height: 40,
      );
      expect(full.length, 10);
      expect(full[1], 0);
      expect(ByteData.view(full.buffer).getUint16(6, Endian.big), 1280);
      expect(incremental[1], 1);
      expect(ByteData.view(incremental.buffer).getUint16(2, Endian.big), 10);
      expect(ByteData.view(incremental.buffer).getUint16(8, Endian.big), 40);
    });

    test('pointer and key events encode RFB bit masks and keysyms', () {
      final Uint8List pointer = buildPointerEvent(
        x: 100,
        y: 200,
        buttonMask: 0x01,
      );
      expect(pointer[0], 5);
      expect(pointer[1], 1);
      expect(ByteData.view(pointer.buffer).getUint16(2, Endian.big), 100);
      expect(ByteData.view(pointer.buffer).getUint16(4, Endian.big), 200);

      final Uint8List key = buildKeyEvent(keysym: X11Keysym.enter, down: true);
      expect(key[0], 4);
      expect(key[1], 1);
      expect(ByteData.view(key.buffer).getUint32(4, Endian.big), 0xff0d);
    });

    test('keysyms cover ASCII, Latin-1 and Unicode', () {
      expect(keysymForCharacter('A'), 0x41);
      expect(keysymForCharacter('é'), 0xe9);
      expect(keysymForCharacter('\n'), 0xff0d);
      expect(keysymForCharacter('😀'), 0x01000000 | 0x1f600);
      expect(
        () => keysymForCharacter(''),
        throwsA(isA<RfbProtocolException>()),
      );
    });
  });

  group('rectangle decoding', () {
    test('pixelToArgb handles little-endian BGRX and RGBX', () {
      // pixel value 0x00ff8040: R=0xff, G=0x80, B=0x40.
      final Uint8List bgrx = Uint8List.fromList(<int>[0x40, 0x80, 0xff, 0]);
      expect(pixelToArgb(bgrx, 0, PixelFormat.x11Bgrx32), 0xffff8040);
      final Uint8List rgbx = Uint8List.fromList(<int>[0xff, 0x80, 0x40, 0]);
      expect(pixelToArgb(rgbx, 0, PixelFormat.rgbx32), 0xffff8040);
    });

    test('pixelToArgb scales 16bpp samples to 8 bits', () {
      const PixelFormat rgb565 = PixelFormat(
        bpp: 16,
        depth: 16,
        bigEndian: false,
        trueColor: true,
        redMax: 31,
        greenMax: 63,
        blueMax: 31,
        redShift: 11,
        greenShift: 5,
        blueShift: 0,
      );
      // 0xf800 = pure red in RGB565 → bytes little-endian 00 f8.
      expect(
        pixelToArgb(Uint8List.fromList(<int>[0x00, 0xf8]), 0, rgb565),
        0xffff0000,
      );
    });

    test('Raw rectangle writes RGBA pixels at the right coordinates', () {
      final RfbFramebuffer fb = RfbFramebuffer(width: 3, height: 2);
      final RfbRectangle rect = RfbRectangle(
        x: 1,
        y: 0,
        width: 2,
        height: 2,
        encoding: RfbEncoding.raw,
      );
      // Two rows of two opaque red pixels in BGRX.
      final Uint8List source = Uint8List.fromList(<int>[
        0,
        0,
        255,
        0,
        0,
        0,
        255,
        0,
        0,
        0,
        255,
        0,
        0,
        0,
        255,
        0,
      ]);
      expect(rawRectangleLength(rect, PixelFormat.x11Bgrx32), 16);
      applyRawRectangle(
        framebuffer: fb.pixels,
        framebufferWidth: fb.width,
        framebufferHeight: fb.height,
        rect: rect,
        source: source,
        sourceOffset: 0,
        format: PixelFormat.x11Bgrx32,
      );
      // (0,0) untouched; (1,0), (2,0), (1,1), (2,1) red.
      expect(fb.pixels.sublist(0, 4), <int>[0, 0, 0, 0]);
      for (final int index in <int>[1, 2, 4, 5]) {
        expect(fb.pixels.sublist(index * 4, index * 4 + 4), <int>[
          255,
          0,
          0,
          255,
        ]);
      }
    });

    test(
      'Raw rectangle clips out-of-bounds pixels without reading past source',
      () {
        final RfbFramebuffer fb = RfbFramebuffer(width: 2, height: 2);
        final RfbRectangle rect = RfbRectangle(
          x: 1,
          y: 1,
          width: 2,
          height: 2,
          encoding: RfbEncoding.raw,
        );
        final Uint8List source = Uint8List(16);
        expect(
          () => applyRawRectangle(
            framebuffer: fb.pixels,
            framebufferWidth: fb.width,
            framebufferHeight: fb.height,
            rect: rect,
            source: source,
            sourceOffset: 0,
            format: PixelFormat.x11Bgrx32,
          ),
          returnsNormally,
        );
      },
    );

    test('CopyRect copies a region and handles overlap', () {
      final RfbFramebuffer fb = RfbFramebuffer(width: 4, height: 1);
      for (int x = 0; x < 4; x++) {
        fb.pixels[x * 4] = x + 1;
      }
      applyCopyRect(
        framebuffer: fb.pixels,
        framebufferWidth: fb.width,
        framebufferHeight: fb.height,
        rect: RfbRectangle(
          x: 1,
          y: 0,
          width: 3,
          height: 1,
          encoding: RfbEncoding.copyRect,
        ),
        srcX: 0,
        srcY: 0,
      );
      expect(
        <int>[fb.pixels[0], fb.pixels[4], fb.pixels[8], fb.pixels[12]],
        <int>[1, 1, 2, 3],
      );
    });

    test('rectangle header and CopyRect source decode big-endian fields', () {
      final Uint8List header = Uint8List.fromList(<int>[
        0, 10, 0, 20, 0, 30, 0, 40, 255, 255, 255, 255, // encoding -1
      ]);
      final RfbRectangle rect = decodeRectangleHeader(header, 0);
      expect(rect.x, 10);
      expect(rect.y, 20);
      expect(rect.width, 30);
      expect(rect.height, 40);
      expect(rect.encoding, -1);
      final ({int x, int y}) src = decodeCopyRectSource(
        Uint8List.fromList(<int>[0, 7, 0, 9]),
        0,
      );
      expect(src.x, 7);
      expect(src.y, 9);
    });

    test('framebuffer snapshot is independent and resize resets pixels', () {
      final RfbFramebuffer fb = RfbFramebuffer(width: 1, height: 1);
      fb.pixels[0] = 42;
      final RfbFramebuffer copy = fb.snapshot();
      fb.pixels[0] = 99;
      expect(copy.pixels[0], 42);
      fb.resize(2, 1);
      expect(fb.pixels.length, 8);
      expect(fb.pixels[0], 0);
    });
  });
}
