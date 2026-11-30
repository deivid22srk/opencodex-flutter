/// Minimal RFB 3.7/3.8 (VNC) client over `dart:io` sockets.
///
/// It asks the server for 32bpp Raw + CopyRect + DesktopSize, keeps a local
/// RGBA framebuffer and publishes snapshots to the UI. Input (pointer/keyboard)
/// is sent back with the standard RFB events so the Codex agent — or the user —
/// can interact with the X11 desktop.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'rfb_protocol.dart';

/// Connection lifecycle exposed to the UI.
enum VncStatus { disconnected, connecting, connected, failed }

class VncConnectionState {
  const VncConnectionState(this.status, [this.message]);

  final VncStatus status;
  final String? message;

  bool get isConnected => status == VncStatus.connected;

  @override
  String toString() => 'VncConnectionState($status, $message)';
}

/// Incremental byte reader for a socket. RFB messages are byte streams, not
/// packets: a rectangle may be split across TCP writes, so every read waits
/// until exactly N bytes are buffered.
class _ByteReader {
  Uint8List _pending = Uint8List(0);
  int _cursor = 0;
  final BytesBuilder _incoming = BytesBuilder(copy: false);
  StreamSubscription<List<int>>? _subscription;
  Completer<void>? _waiter;
  int _needed = 0;
  bool _done = false;
  Object? _error;

  int get available => _pending.length - _cursor;

  void attach(Socket socket) {
    detach();
    _subscription = socket.listen(
      _onData,
      onError: (Object error) {
        _error = error;
        _release();
      },
      onDone: () {
        _done = true;
        _release();
      },
      cancelOnError: true,
    );
  }

  void detach() {
    _subscription?.cancel();
    _subscription = null;
    _pending = Uint8List(0);
    _cursor = 0;
    _waiter = null;
    _done = false;
    _error = null;
  }

  void _onData(List<int> chunk) {
    _incoming.add(chunk);
    if (_incoming.isNotEmpty) {
      final List<int> merged = <int>[
        ..._pending.sublist(_cursor),
        ..._incoming.takeBytes(),
      ];
      _pending = Uint8List.fromList(merged);
      _cursor = 0;
    }
    _release();
  }

  void _release() {
    final Completer<void>? waiter = _waiter;
    if (waiter != null && !waiter.isCompleted && available >= _needed) {
      _waiter = null;
      waiter.complete();
    }
  }

  Future<Uint8List> read(int count) async {
    if (count < 0) {
      throw const RfbProtocolException('Leitura negativa');
    }
    while (available < count) {
      if (_error != null) {
        throw RfbProtocolException('Erro de rede: $_error');
      }
      if (_done) {
        throw const RfbProtocolException('Servidor VNC fechou a conexão');
      }
      _needed = count;
      final Completer<void> waiter = Completer<void>();
      _waiter = waiter;
      await waiter.future;
    }
    final Uint8List result = Uint8List.fromList(
      _pending.sublist(_cursor, _cursor + count),
    );
    _cursor += count;
    if (_cursor == _pending.length) {
      _pending = Uint8List(0);
      _cursor = 0;
    }
    return result;
  }

  Future<int> readUint16() async {
    final Uint8List bytes = await read(2);
    return (bytes[0] << 8) | bytes[1];
  }

  Future<int> readUint32() async {
    final Uint8List bytes = await read(4);
    return (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
  }
}

/// A connected VNC session. One instance owns one socket.
class VncClient {
  VncClient({
    this.host = '127.0.0.1',
    this.port = 5900,
    this.pixelFormat = PixelFormat.x11Bgrx32,
  });

  final String host;
  final int port;
  final PixelFormat pixelFormat;

  final _ByteReader _reader = _ByteReader();
  final StreamController<RfbFramebuffer> _frames =
      StreamController<RfbFramebuffer>.broadcast();
  final StreamController<VncConnectionState> _states =
      StreamController<VncConnectionState>.broadcast();

  Socket? _socket;
  RfbFramebuffer? _framebuffer;
  VncConnectionState _state = const VncConnectionState(VncStatus.disconnected);

  Stream<RfbFramebuffer> get frames => _frames.stream;
  Stream<VncConnectionState> get states => _states.stream;
  VncConnectionState get state => _state;
  RfbFramebuffer? get framebuffer => _framebuffer;
  bool get isConnected => _socket != null;

  void _emitState(VncStatus status, [String? message]) {
    _state = VncConnectionState(status, message);
    if (!_states.isClosed) _states.add(_state);
  }

  /// Connects, negotiates RFB and starts the update loop. Throws on failure;
  /// the [states] stream also reports the transition to [VncStatus.failed].
  Future<void> connect() async {
    if (_socket != null) return;
    _emitState(VncStatus.connecting);
    try {
      final Socket socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 5),
      );
      _socket = socket;
      _reader.attach(socket);
      socket.add(buildVersionHandshake());

      final Uint8List versionBytes = await _reader.read(12);
      final String version = String.fromCharCodes(versionBytes).trim();
      final RegExpMatch? match = RegExp(r'^RFB\s+00(\d)\.00(\d)$')
          .firstMatch(version);
      if (match == null) {
        throw RfbProtocolException('Versão RFB inesperada: "$version"');
      }
      final int major = int.parse(match.group(1)!);
      final int minor = int.parse(match.group(2)!);
      if (major != 3 || minor < 7) {
        throw RfbProtocolException(
          'Servidor RFB $version não suportado (necessário 3.7+)',
        );
      }

      if (minor >= 8) {
        final int count = (await _reader.read(1)).first;
        if (count == 0 || count > 32) {
          throw RfbProtocolException('Lista de segurança inválida ($count)');
        }
        final Uint8List types = await _reader.read(count);
        if (!types.contains(1)) {
          throw const RfbProtocolException(
            'Servidor não oferece autenticação "None"',
          );
        }
        socket.add(<int>[1]);
      } else {
        final int securityType = (await _reader.read(4)).first;
        if (securityType != 1) {
          throw const RfbProtocolException(
            'Servidor RFB 3.3 exige autenticação não suportada',
          );
        }
      }

      final Uint8List securityResult = await _reader.read(4);
      final ByteData security = ByteData.view(securityResult.buffer);
      if (security.getUint32(0, Endian.big) != 0) {
        throw const RfbProtocolException('Servidor recusou a conexão');
      }

      socket.add(<int>[1]); // ClientInit: shared session
      final Uint8List init = await _reader.read(24);
      final ByteData initData = ByteData.view(init.buffer);
      final int width = initData.getUint16(0, Endian.big);
      final int height = initData.getUint16(2, Endian.big);
      final int nameLength = initData.getUint32(20, Endian.big);
      if (nameLength > 4096) {
        throw const RfbProtocolException('Nome do servidor muito longo');
      }
      if (nameLength > 0) await _reader.read(nameLength);

      _framebuffer = RfbFramebuffer(width: width, height: height);
      socket.add(buildSetPixelFormat(pixelFormat));
      socket.add(buildSetEncodings(RfbEncoding.requested));
      socket.add(
        buildFramebufferUpdateRequest(
          incremental: false,
          x: 0,
          y: 0,
          width: width,
          height: height,
        ),
      );
      _emitState(VncStatus.connected);
      unawaited(_listenLoop());
    } catch (error) {
      final String message = error is RfbProtocolException
          ? error.message
          : '$error';
      _emitState(VncStatus.failed, message);
      disconnect();
      rethrow;
    }
  }

  /// Reads server messages until the socket closes. Never throws out of the
  /// loop: failures are published on [states] and the socket is closed.
  Future<void> _listenLoop() async {
    try {
      while (_socket != null) {
        final int type = (await _reader.read(1)).first;
        switch (type) {
          case 0: // FramebufferUpdate
            await _handleFramebufferUpdate();
          case 1: // SetColourMapEntries (never negotiated)
            await _reader.read(6);
            final int count = await _reader.readUint16();
            await _reader.read(count * 6);
          case 2: // Bell
            break;
          case 3: // ServerCutText
            await _reader.read(4);
            final int length = await _reader.readUint32();
            if (length > 1024 * 1024) {
              throw const RfbProtocolException('ServerCutText muito grande');
            }
            await _reader.read(length);
          default:
            throw RfbProtocolException('Mensagem RFB desconhecida: $type');
        }
      }
    } catch (error) {
      final String message = error is RfbProtocolException
          ? error.message
          : '$error';
      _emitState(VncStatus.failed, message);
      disconnect();
    }
  }

  Future<void> _handleFramebufferUpdate() async {
    final RfbFramebuffer frame = _framebuffer!;
    await _reader.read(3); // padding
    final int count = await _reader.readUint16();
    bool resized = false;

    for (int i = 0; i < count; i++) {
      final RfbRectangle rect = decodeRectangleHeader(
        await _reader.read(12),
        0,
      );
      switch (rect.encoding) {
        case RfbEncoding.raw:
          final int length = rawRectangleLength(rect, pixelFormat);
          final Uint8List pixels = await _reader.read(length);
          applyRawRectangle(
            framebuffer: frame.pixels,
            framebufferWidth: frame.width,
            framebufferHeight: frame.height,
            rect: rect,
            source: pixels,
            sourceOffset: 0,
            format: pixelFormat,
          );
        case RfbEncoding.copyRect:
          final ({int x, int y}) src = decodeCopyRectSource(
            await _reader.read(4),
            0,
          );
          applyCopyRect(
            framebuffer: frame.pixels,
            framebufferWidth: frame.width,
            framebufferHeight: frame.height,
            rect: rect,
            srcX: src.x,
            srcY: src.y,
          );
        case RfbEncoding.desktopSize:
          if (rect.width > 0 && rect.height > 0) {
            frame.resize(rect.width, rect.height);
            resized = true;
          }
        default:
          throw RfbProtocolException(
            'Encoding RFB ${rect.encoding} não suportado pelo visualizador',
          );
      }
    }

    _socket?.add(
      buildFramebufferUpdateRequest(
        incremental: !resized,
        x: 0,
        y: 0,
        width: frame.width,
        height: frame.height,
      ),
    );
    if (!_frames.isClosed) _frames.add(frame.snapshot());
  }

  void sendPointer({required int x, required int y, required int buttonMask}) {
    final Socket? socket = _socket;
    if (socket == null) return;
    socket.add(buildPointerEvent(x: x, y: y, buttonMask: buttonMask));
  }

  /// Presses and immediately releases a key (typical for a tap on the
  /// on-screen keyboard). [down] is exposed for completeness.
  void sendKey(int keysym, {bool down = true}) {
    final Socket? socket = _socket;
    if (socket == null) return;
    socket.add(buildKeyEvent(keysym: keysym, down: down));
    if (down) socket.add(buildKeyEvent(keysym: keysym, down: false));
  }

  /// Closes the socket and streams. Safe to call repeatedly.
  void disconnect() {
    final Socket? socket = _socket;
    _socket = null;
    _reader.detach();
    socket?.destroy();
    if (_state.status != VncStatus.disconnected) {
      _emitState(VncStatus.disconnected);
    }
    if (!_frames.isClosed) _frames.close();
    if (!_states.isClosed) _states.close();
  }

  void dispose() {
    disconnect();
  }
}
