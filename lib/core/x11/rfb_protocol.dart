/// Minimal RFB (VNC) protocol primitives — pure, dependency-free and testable.
///
/// Only the pieces needed by the X11 viewer are implemented:
///  * handshake messages (client → server);
///  * a 32bpp pixel format (X11's little-endian BGRX layout);
///  * Raw (0) and CopyRect (1) rectangle decoding;
///  * the DesktopSize (-223) pseudo-encoding for resolution changes.
///
/// No `dart:io` lives here: decoding is deterministic so it can be unit-tested
/// without a socket. Tight/Hextile are intentionally NOT requested (see
/// docs/x11.md) — a viewer that only asks for Raw + CopyRect cannot receive
/// them from a conforming server.
library;

import 'dart:typed_data';

/// RFB protocol version advertised by the client (3.8, with 3.7 fallback).
const String rfbClientVersion = 'RFB 003.008\n';

/// RFB encodings used by the viewer.
class RfbEncoding {
  RfbEncoding._();

  static const int raw = 0;
  static const int copyRect = 1;
  static const int hextile = 5;
  static const int tight = 7;

  /// Pseudo-encoding: the server reports a framebuffer resize.
  static const int desktopSize = -223;

  /// Pseudo-encoding: cursor shape changes (not requested by the viewer).
  static const int cursor = -224;

  /// Pseudo-encoding: extended desktop size (not requested by the viewer).
  static const int extendedDesktopSize = -225;

  /// Encodings requested by the viewer, in preference order.
  static const List<int> requested = <int>[raw, copyRect, desktopSize];
}

/// Protocol-level error with a message safe to display in the UI.
class RfbProtocolException implements Exception {
  const RfbProtocolException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One rectangle header from a FramebufferUpdate message.
class RfbRectangle {
  const RfbRectangle({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.encoding,
  });

  final int x;
  final int y;
  final int width;
  final int height;
  final int encoding;

  @override
  String toString() => 'RfbRectangle($x,$y ${width}x$height enc=$encoding)';
}

/// A pixel format as defined by RFB §5.6.2 (16 bytes on the wire).
class PixelFormat {
  const PixelFormat({
    required this.bpp,
    required this.depth,
    required this.bigEndian,
    required this.trueColor,
    required this.redMax,
    required this.greenMax,
    required this.blueMax,
    required this.redShift,
    required this.greenShift,
    required this.blueShift,
  });

  /// Standard X11 24-bit visual: red at bit 16, blue at bit 0, little-endian
  /// memory order (bytes B, G, R, X). This is what Xvfb/x11vnc expose by
  /// default and what the viewer asks the server to send.
  static const PixelFormat x11Bgrx32 = PixelFormat(
    bpp: 32,
    depth: 24,
    bigEndian: false,
    trueColor: true,
    redMax: 255,
    greenMax: 255,
    blueMax: 255,
    redShift: 16,
    greenShift: 8,
    blueShift: 0,
  );

  /// Alternative 32bpp layout (memory bytes R, G, B, X) — used by some
  /// servers; supported by the decoder so hand-written test data can use it.
  static const PixelFormat rgbx32 = PixelFormat(
    bpp: 32,
    depth: 24,
    bigEndian: false,
    trueColor: true,
    redMax: 255,
    greenMax: 255,
    blueMax: 255,
    redShift: 0,
    greenShift: 8,
    blueShift: 16,
  );

  final int bpp;
  final int depth;
  final bool bigEndian;
  final bool trueColor;
  final int redMax;
  final int greenMax;
  final int blueMax;
  final int redShift;
  final int greenShift;
  final int blueShift;

  int get bytesPerPixel => bpp ~/ 8;

  factory PixelFormat.fromBytes(List<int> bytes) {
    if (bytes.length < 16) {
      throw const RfbProtocolException('PixelFormat incompleto (< 16 bytes)');
    }
    final ByteData data = ByteData.sublistView(
      bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
    );
    return PixelFormat(
      bpp: bytes[0],
      depth: bytes[1],
      bigEndian: bytes[2] != 0,
      trueColor: bytes[3] != 0,
      redMax: data.getUint16(4, Endian.big),
      greenMax: data.getUint16(6, Endian.big),
      blueMax: data.getUint16(8, Endian.big),
      redShift: bytes[10],
      greenShift: bytes[11],
      blueShift: bytes[12],
    );
  }

  Uint8List toBytes() {
    final Uint8List out = Uint8List(16);
    final ByteData data = ByteData.view(out.buffer);
    out[0] = bpp;
    out[1] = depth;
    out[2] = bigEndian ? 1 : 0;
    out[3] = trueColor ? 1 : 0;
    data.setUint16(4, redMax, Endian.big);
    data.setUint16(6, greenMax, Endian.big);
    data.setUint16(8, blueMax, Endian.big);
    out[10] = redShift;
    out[11] = greenShift;
    out[12] = blueShift;
    return out;
  }

  @override
  bool operator ==(Object other) =>
      other is PixelFormat &&
      other.bpp == bpp &&
      other.depth == depth &&
      other.bigEndian == bigEndian &&
      other.trueColor == trueColor &&
      other.redMax == redMax &&
      other.greenMax == greenMax &&
      other.blueMax == blueMax &&
      other.redShift == redShift &&
      other.greenShift == greenShift &&
      other.blueShift == blueShift;

  @override
  int get hashCode => Object.hash(
    bpp,
    depth,
    bigEndian,
    trueColor,
    redMax,
    greenMax,
    blueMax,
    redShift,
    greenShift,
    blueShift,
  );
}

/// Mutable RGBA framebuffer (one byte per channel, row-major).
class RfbFramebuffer {
  RfbFramebuffer({required this.width, required this.height, Uint8List? pixels})
    : pixels = pixels ?? Uint8List(width * height * 4);

  int width;
  int height;
  Uint8List pixels;

  /// Resizing drops the old content: a new DesktopSize means a new screen.
  void resize(int newWidth, int newHeight) {
    width = newWidth;
    height = newHeight;
    pixels = Uint8List(newWidth * newHeight * 4);
  }

  /// Independent snapshot so the UI never paints a buffer being mutated by
  /// the receive loop.
  RfbFramebuffer snapshot() => RfbFramebuffer(
    width: width,
    height: height,
    pixels: Uint8List.fromList(pixels),
  );
}

// ---------------------------------------------------------------------------
// Outgoing message builders (all pure)
// ---------------------------------------------------------------------------

/// 12-byte RFB version handshake from client to server.
Uint8List buildVersionHandshake([String version = rfbClientVersion]) {
  final List<int> bytes = version.codeUnits;
  if (bytes.length != 12) {
    throw ArgumentError.value(version, 'version', 'must be exactly 12 bytes');
  }
  return Uint8List.fromList(bytes);
}

/// SetPixelFormat (msg-type 0) with a 3-byte padding and 16-byte format.
Uint8List buildSetPixelFormat(PixelFormat format) {
  final Uint8List out = Uint8List(20);
  out[0] = 0;
  out.setRange(4, 20, format.toBytes());
  return out;
}

/// SetEncodings (msg-type 2): count is signed big-endian int16.
Uint8List buildSetEncodings(List<int> encodings) {
  final Uint8List out = Uint8List(4 + encodings.length * 4);
  final ByteData data = ByteData.view(out.buffer);
  out[0] = 2;
  data.setUint16(2, encodings.length, Endian.big);
  for (int i = 0; i < encodings.length; i++) {
    data.setInt32(4 + i * 4, encodings[i], Endian.big);
  }
  return out;
}

/// FramebufferUpdateRequest (msg-type 3).
Uint8List buildFramebufferUpdateRequest({
  required bool incremental,
  required int x,
  required int y,
  required int width,
  required int height,
}) {
  final Uint8List out = Uint8List(10);
  final ByteData data = ByteData.view(out.buffer);
  out[0] = 3;
  out[1] = incremental ? 1 : 0;
  data.setUint16(2, x, Endian.big);
  data.setUint16(4, y, Endian.big);
  data.setUint16(6, width, Endian.big);
  data.setUint16(8, height, Endian.big);
  return out;
}

/// PointerEvent (msg-type 5). [buttonMask] is the RFB bit mask:
/// bit 0 = left, bit 1 = middle, bit 2 = right.
Uint8List buildPointerEvent({
  required int x,
  required int y,
  required int buttonMask,
}) {
  final Uint8List out = Uint8List(6);
  final ByteData data = ByteData.view(out.buffer);
  out[0] = 5;
  out[1] = buttonMask & 0x07;
  data.setUint16(2, x, Endian.big);
  data.setUint16(4, y, Endian.big);
  return out;
}

/// KeyEvent (msg-type 4): press/release of an X11 keysym.
Uint8List buildKeyEvent({required int keysym, required bool down}) {
  final Uint8List out = Uint8List(8);
  final ByteData data = ByteData.view(out.buffer);
  out[0] = 4;
  out[1] = down ? 1 : 0;
  data.setUint32(4, keysym, Endian.big);
  return out;
}

/// Maps a Dart character to an X11 keysym. ASCII and Latin-1 map directly;
/// Unicode above U+00FF uses the standard 0x01000000 offset.
int keysymForCharacter(String character) {
  if (character.isEmpty) {
    throw const RfbProtocolException('keysym vazio');
  }
  final int cp = character.runes.first;
  if (cp >= 0x20 && cp <= 0x7e) return cp; // printable ASCII
  if (cp == 0x0a) return 0xff0d; // newline → Return
  if (cp == 0x09) return 0xff09; // Tab
  if (cp < 0x100) return cp; // Latin-1
  return 0x01000000 | cp;
}

/// Well-known non-printable keysyms used by the on-screen keyboard.
class X11Keysym {
  X11Keysym._();

  static const int backSpace = 0xff08;
  static const int tab = 0xff09;
  static const int enter = 0xff0d;
  static const int escape = 0xff1b;
  static const int space = 0x020;
}

// ---------------------------------------------------------------------------
// Incoming rectangle decoding (all pure)
// ---------------------------------------------------------------------------

/// Number of raw bytes carried by a rectangle in [format].
int rawRectangleLength(RfbRectangle rect, PixelFormat format) =>
    rect.width * rect.height * format.bytesPerPixel;

/// Converts one encoded pixel into an ARGB integer (alpha always 0xFF).
int pixelToArgb(Uint8List bytes, int offset, PixelFormat format) {
  final int count = format.bytesPerPixel;
  if (count != 1 && count != 2 && count != 4) {
    throw RfbProtocolException('bpp ${format.bpp} não suportado');
  }
  int value = 0;
  if (format.bigEndian) {
    for (int i = 0; i < count; i++) {
      value = (value << 8) | bytes[offset + i];
    }
  } else {
    for (int i = count - 1; i >= 0; i--) {
      value = (value << 8) | bytes[offset + i];
    }
  }
  if (!format.trueColor || format.redMax == 0) {
    // Non-true-colour formats need a colour map, which the viewer never
    // negotiates. Fall back to greyscale rather than crash.
    final int grey = value & 0xff;
    return 0xff000000 | (grey << 16) | (grey << 8) | grey;
  }
  final int r = _scaleSample(
    (value >> format.redShift) & format.redMax,
    format.redMax,
  );
  final int g = _scaleSample(
    (value >> format.greenShift) & format.greenMax,
    format.greenMax,
  );
  final int b = _scaleSample(
    (value >> format.blueShift) & format.blueMax,
    format.blueMax,
  );
  return 0xff000000 | (r << 16) | (g << 8) | b;
}

int _scaleSample(int value, int max) => max == 0 ? 0 : (value * 255) ~/ max;

/// Applies a Raw rectangle. Pixels outside the framebuffer are counted (so the
/// caller can advance the stream) but not written.
void applyRawRectangle({
  required Uint8List framebuffer,
  required int framebufferWidth,
  required int framebufferHeight,
  required RfbRectangle rect,
  required Uint8List source,
  required int sourceOffset,
  required PixelFormat format,
}) {
  final int bpp = format.bytesPerPixel;
  for (int row = 0; row < rect.height; row++) {
    final int dstY = rect.y + row;
    if (dstY < 0 || dstY >= framebufferHeight) continue;
    for (int col = 0; col < rect.width; col++) {
      final int dstX = rect.x + col;
      if (dstX < 0 || dstX >= framebufferWidth) continue;
      final int src = sourceOffset + (row * rect.width + col) * bpp;
      final int argb = pixelToArgb(source, src, format);
      final int dst = (dstY * framebufferWidth + dstX) * 4;
      framebuffer[dst] = (argb >> 16) & 0xff;
      framebuffer[dst + 1] = (argb >> 8) & 0xff;
      framebuffer[dst + 2] = argb & 0xff;
      framebuffer[dst + 3] = 0xff;
    }
  }
}

/// Applies a CopyRect rectangle: copy from (srcX, srcY) into [rect].
/// A per-row temporary makes overlapping source/destination safe.
void applyCopyRect({
  required Uint8List framebuffer,
  required int framebufferWidth,
  required int framebufferHeight,
  required RfbRectangle rect,
  required int srcX,
  required int srcY,
}) {
  for (int row = 0; row < rect.height; row++) {
    final int dstY = rect.y + row;
    final int fromY = srcY + row;
    if (dstY < 0 ||
        dstY >= framebufferHeight ||
        fromY < 0 ||
        fromY >= framebufferHeight) {
      continue;
    }
    // Snapshot the source row first: source and destination may overlap.
    final Uint8List sourceRow = Uint8List(rect.width * 4);
    for (int col = 0; col < rect.width; col++) {
      final int fromX = srcX + col;
      if (fromX < 0 || fromX >= framebufferWidth) continue;
      final int from = (fromY * framebufferWidth + fromX) * 4;
      for (int channel = 0; channel < 4; channel++) {
        sourceRow[col * 4 + channel] = framebuffer[from + channel];
      }
    }
    for (int col = 0; col < rect.width; col++) {
      final int dstX = rect.x + col;
      if (dstX < 0 || dstX >= framebufferWidth) continue;
      final int dst = (dstY * framebufferWidth + dstX) * 4;
      for (int channel = 0; channel < 4; channel++) {
        framebuffer[dst + channel] = sourceRow[col * 4 + channel];
      }
    }
  }
}

/// Reads a rect header (12 bytes: x, y, w, h, encoding) into [RfbRectangle].
RfbRectangle decodeRectangleHeader(Uint8List header, int offset) {
  if (header.length - offset < 12) {
    throw const RfbProtocolException('Cabeçalho de retângulo incompleto');
  }
  final ByteData data = ByteData.view(
    header.buffer,
    header.offsetInBytes + offset,
    12,
  );
  return RfbRectangle(
    x: data.getUint16(0, Endian.big),
    y: data.getUint16(2, Endian.big),
    width: data.getUint16(4, Endian.big),
    height: data.getUint16(6, Endian.big),
    encoding: data.getInt32(8, Endian.big),
  );
}

/// Decodes a CopyRect payload (4 bytes: srcX, srcY) into a record-like pair.
({int x, int y}) decodeCopyRectSource(Uint8List bytes, int offset) {
  final ByteData data = ByteData.view(bytes.buffer, bytes.offsetInBytes, 4);
  return (
    x: data.getUint16(offset, Endian.big),
    y: data.getUint16(offset + 2, Endian.big),
  );
}
