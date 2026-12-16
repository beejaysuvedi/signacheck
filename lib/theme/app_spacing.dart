import 'package:flutter/material.dart';

/// Spacing, radius and elevation constants.
///
/// Using a shared scale keeps padding and corner radii identical on every
/// screen, which is what makes an interface feel "designed" rather than
/// assembled by accident.
abstract class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 40;

  /// Default horizontal page padding.
  static const double page = 20;
}

abstract class AppRadius {
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 18;
  static const double xl = 24;
  static const double pill = 999;
}

/// Soft, low-contrast shadows. Cards use one shared shadow so the depth
/// language stays consistent across the app.
abstract class AppShadows {
  static const List<BoxShadow> card = [
    BoxShadow(
      color: Color(0x0D0B2450), // 5% secondary navy
      blurRadius: 24,
      offset: Offset(0, 8),
    ),
  ];

  static const List<BoxShadow> soft = [
    BoxShadow(
      color: Color(0x0A0B2450), // 4%
      blurRadius: 12,
      offset: Offset(0, 4),
    ),
  ];
}

