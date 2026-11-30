/// Custom app logo: a chevron-terminal mark drawn with CustomPainter.
/// Original artwork — nothing copied from any product.
library;

import 'package:flutter/material.dart';

import '../../design_system/theme.dart';

class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.size = 48,
    this.color,
    this.background,
    this.showBackground = true,
  });

  final double size;
  final Color? color;
  final Color? background;
  final bool showBackground;

  @override
  Widget build(BuildContext context) {
    final Color c = color ?? Theme.of(context).colorScheme.primary;
    final Color bg = background ?? context.oc.surfaceHigh;
    final Widget mark = SizedBox(
      width: size,
      height: size,
      child: showBackground
          ? Container(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(size * 0.28),
              ),
              child: CustomPaint(painter: _ChevronPainter(c)),
            )
          : CustomPaint(painter: _ChevronPainter(c)),
    );
    return mark;
  }
}

class _ChevronPainter extends CustomPainter {
  _ChevronPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.085
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final double w = size.width;
    final double h = size.height;
    final double inset = w * 0.26;

    // Chevron ">"
    final Path chevron = Path()
      ..moveTo(inset, h * 0.30)
      ..lineTo(inset + w * 0.20, h * 0.50)
      ..lineTo(inset, h * 0.70);
    canvas.drawPath(chevron, paint);

    // Underscore cursor
    final Paint underscore = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.085
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(w * 0.55, h * 0.70),
      Offset(w * 0.72, h * 0.70),
      underscore,
    );
  }

  @override
  bool shouldRepaint(covariant _ChevronPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Subtle dot-grid background used on the empty states (Claude-like warmth).
class DotGridBackground extends StatelessWidget {
  const DotGridBackground({
    super.key,
    required this.color,
    this.spacing = 22,
    this.child,
  });

  final Color color;
  final double spacing;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        CustomPaint(painter: _DotGridPainter(color, spacing)),
        if (child != null) child!,
      ],
    );
  }
}

class _DotGridPainter extends CustomPainter {
  _DotGridPainter(this.color, this.spacing);
  final Color color;
  final double spacing;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = color;
    for (double x = 0; x < size.width; x += spacing) {
      for (double y = 0; y < size.height; y += spacing) {
        canvas.drawCircle(Offset(x, y), 1.1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.spacing != spacing;
}
