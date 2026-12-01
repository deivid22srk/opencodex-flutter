/// Live VNC framebuffer surface with pointer-event mapping.
///
/// The frame is decoded to a `dart:ui` image once per snapshot (the provider
/// emits copies, never mutates a buffer being painted). Layout uses
/// `BoxFit.contain` semantics and pointer coordinates are mapped back to
/// framebuffer pixels before being sent over RFB.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui show Image, PixelFormat, decodeImageFromPixels;

import 'package:material_ui/material_ui.dart';

import '../../design_system/theme.dart';

import '../../core/x11/rfb_protocol.dart';

class X11FrameView extends StatefulWidget {
  const X11FrameView({
    super.key,
    required this.frame,
    required this.buttonMask,
    required this.onPointer,
  });

  final RfbFramebuffer? frame;

  /// Currently selected RFB button mask (1 left, 2 middle, 4 right).
  final int buttonMask;

  /// Called with framebuffer coordinates and a button mask (0 on release).
  final void Function(int x, int y, int mask) onPointer;

  @override
  State<X11FrameView> createState() => _X11FrameViewState();
}

class _X11FrameViewState extends State<X11FrameView> {
  ui.Image? _image;
  RfbFramebuffer? _pending;
  bool _decoding = false;
  double _scale = 1;
  Offset _origin = Offset.zero;
  Offset? _lastPosition;

  @override
  void initState() {
    super.initState();
    if (widget.frame != null) _scheduleDecode(widget.frame!);
  }

  @override
  void didUpdateWidget(covariant X11FrameView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.frame != null && !identical(widget.frame, oldWidget.frame)) {
      _scheduleDecode(widget.frame!);
    }
  }

  void _scheduleDecode(RfbFramebuffer frame) {
    _pending = frame;
    if (!_decoding) unawaited(_drain());
  }

  Future<void> _drain() async {
    final RfbFramebuffer? frame = _pending;
    if (frame == null || !mounted) return;
    _pending = null;
    _decoding = true;
    try {
      // Flutter 3.5x exposes only the callback form of decodeImageFromPixels
      // (the Future-returning overload was removed). Bridge it with a
      // Completer so the decode stays awaitable and errors stay catchable.
      final Completer<ui.Image> completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        frame.pixels,
        frame.width,
        frame.height,
        ui.PixelFormat.rgba8888,
        (ui.Image image) => completer.complete(image),
      );
      final ui.Image decoded = await completer.future;
      if (!mounted) {
        decoded.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = decoded;
      });
    } catch (_) {
      // A malformed/oversized frame must not take down the viewer.
    } finally {
      _decoding = false;
    }
    if (_pending != null) unawaited(_drain());
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  void _layout(BoxConstraints constraints) {
    final RfbFramebuffer? frame = widget.frame;
    if (frame == null || frame.width <= 0 || frame.height <= 0) {
      _scale = 1;
      _origin = Offset.zero;
      return;
    }
    _scale = math.min(
      constraints.maxWidth / frame.width,
      constraints.maxHeight / frame.height,
    );
    if (_scale.isNaN || _scale.isInfinite || _scale <= 0) _scale = 1;
    _origin = Offset(
      (constraints.maxWidth - frame.width * _scale) / 2,
      (constraints.maxHeight - frame.height * _scale) / 2,
    );
  }

  void _emit(Offset local, int mask) {
    final RfbFramebuffer? frame = widget.frame;
    if (frame == null) return;
    final double x = (local.dx - _origin.dx) / _scale;
    final double y = (local.dy - _origin.dy) / _scale;
    if (x < 0 || y < 0 || x >= frame.width || y >= frame.height) return;
    widget.onPointer(x.toInt(), y.toInt(), mask);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _layout(constraints);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanDown: (DragDownDetails details) {
            _lastPosition = details.localPosition;
            _emit(details.localPosition, widget.buttonMask);
          },
          onPanUpdate: (DragUpdateDetails details) {
            _lastPosition = details.localPosition;
            _emit(details.localPosition, widget.buttonMask);
          },
          onPanEnd: (_) {
            if (_lastPosition != null) _emit(_lastPosition!, 0);
            _lastPosition = null;
          },
          onPanCancel: () {
            if (_lastPosition != null) _emit(_lastPosition!, 0);
            _lastPosition = null;
          },
          child: CustomPaint(
            size: constraints.biggest,
            painter: _FramePainter(
              image: _image,
              scale: _scale,
              origin: _origin,
              frameWidth: widget.frame?.width ?? 0,
              frameHeight: widget.frame?.height ?? 0,
              // Theme-derived (was hard-coded #070605) so the light theme
              // paints the letterbox with the code background too.
              background: context.oc.codeBackground,
            ),
          ),
        );
      },
    );
  }
}

class _FramePainter extends CustomPainter {
  const _FramePainter({
    required this.image,
    required this.scale,
    required this.origin,
    required this.frameWidth,
    required this.frameHeight,
    required this.background,
  });

  final ui.Image? image;
  final double scale;
  final Offset origin;
  final int frameWidth;
  final int frameHeight;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final ui.Image? current = image;
    if (current == null) return;
    final Rect src = Rect.fromLTWH(
      0,
      0,
      current.width.toDouble(),
      current.height.toDouble(),
    );
    final Rect dst = Rect.fromLTWH(
      origin.dx,
      origin.dy,
      frameWidth * scale,
      frameHeight * scale,
    );
    canvas.drawImageRect(current, src, dst, Paint());
  }

  @override
  bool shouldRepaint(covariant _FramePainter old) =>
      old.image != image ||
      old.scale != scale ||
      old.origin != origin ||
      old.frameWidth != frameWidth ||
      old.frameHeight != frameHeight;
}
