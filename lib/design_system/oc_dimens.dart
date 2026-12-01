/// Spacing, radius, elevation and motion tokens.
library;

import 'package:material_ui/material_ui.dart';

/// App version string shown in the shell footer and Settings (single
/// source; keep in sync with pubspec.yaml `version`).
const String ocAppVersion = 'v0.1.5+6';

class OcSpace {
  OcSpace._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

class OcRadius {
  OcRadius._();
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double composer = 24;
  static const double sheet = 24;
  static const double full = 999;
}

class OcMotion {
  OcMotion._();
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration slow = Duration(milliseconds: 380);

  /// Skeleton shimmer cycle (longer than [slow] on purpose).
  static const Duration shimmer = Duration(milliseconds: 1100);

  /// AnimatedBuilder fade for user/agent message bubbles.
  static const Duration bubbleFade = Duration(milliseconds: 800);
  static const Curve emphasized = Curves.easeOutCubic;
  static const Curve emphasizedInOut = Curves.easeInOutCubicEmphasized;
  static const Curve spring = Curves.easeOutBack;
}

/// Elevated card shadows tuned for the warm charcoal surfaces.
class OcShadow {
  OcShadow._();
  static const List<BoxShadow> soft = [
    BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 2)),
    BoxShadow(color: Color(0x0F000000), blurRadius: 24, offset: Offset(0, 6)),
  ];
  static const List<BoxShadow> composer = [
    BoxShadow(color: Color(0x1A000000), blurRadius: 18, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x12000000), blurRadius: 40, offset: Offset(0, 12)),
  ];
}
