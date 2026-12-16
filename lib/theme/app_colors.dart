import 'package:flutter/material.dart';

/// Central colour palette for SignaCheck.
///
/// Every colour used anywhere in the app is defined here so the whole
/// interface stays consistent and can be re-branded from a single file.
abstract class AppColors {
  // Brand colours
  static const Color primaryNavy = Color(0xFF061638);
  static const Color secondaryNavy = Color(0xFF0B2450);
  static const Color primaryBlue = Color(0xFF1769E0);
  static const Color accentCyan = Color(0xFF19B5F5);

  // Surfaces
  static const Color background = Color(0xFFF5F8FF);
  static const Color surface = Color(0xFFFFFFFF);

  // Text
  static const Color primaryText = Color(0xFF172B4D);
  static const Color secondaryText = Color(0xFF718096);

  // Status
  static const Color success = Color(0xFF16A579);
  static const Color warning = Color(0xFFF4A62A);
  static const Color error = Color(0xFFE65353);

  // Supporting neutrals (derived, keep subtle)
  static const Color border = Color(0xFFE4EBF7);
  static const Color divider = Color(0xFFEDF2FB);
  static const Color primaryBlueSoft = Color(0xFFE8F1FE);
  static const Color cyanSoft = Color(0xFFE4F6FE);
  static const Color successSoft = Color(0xFFE4F6F1);
  static const Color warningSoft = Color(0xFFFDF2E1);
  static const Color errorSoft = Color(0xFFFCEAEA);

  // On-dark helpers
  static const Color onDarkText = Color(0xFFFFFFFF);
  static const Color onDarkTextMuted = Color(0xB3FFFFFF); // white 70%
  static const Color onDarkTextFaint = Color(0x8AFFFFFF); // white 54%
}
