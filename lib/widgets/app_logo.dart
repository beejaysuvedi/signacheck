import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// SignaCheck brand mark: a handwritten signature stroke framed by
/// scanning brackets.
///
/// The logo is drawn with `CustomPainter` instead of an image asset so it
/// stays crisp at any size, costs no load time and can be re-coloured.
class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.size = 48,
    this.strokeColor = Colors.white,
    this.bracketColor = AppColors.accentCyan,
    this.showBrackets = true,
  });

  /// Overall square size of the mark.
  final double size;

  /// Colour of the handwritten stroke.
  final Color strokeColor;

  /// Colour of the four scanning brackets.
  final Color bracketColor;

  /// When false only the signature stroke is painted (useful on light
  /// surfaces where the brackets would be too loud).
  final bool showBrackets;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _LogoPainter(
          strokeColor: strokeColor,
          bracketColor: bracketColor,
          showBrackets: showBrackets,
        ),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter({
    required this.strokeColor,
    required this.bracketColor,
    required this.showBrackets,
  });

  final Color strokeColor;
  final Color bracketColor;
  final bool showBrackets;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    if (showBrackets) {
      final Paint bracketPaint = Paint()
        ..color = bracketColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.055
        ..strokeCap = StrokeCap.round;

      final double inset = w * 0.04;
      final double len = w * 0.24;

      // Top-left
      canvas.drawPath(
        Path()
          ..moveTo(inset, inset + len)
          ..lineTo(inset, inset)
          ..lineTo(inset + len, inset),
        bracketPaint,
      );
      // Top-right
      canvas.drawPath(
        Path()
          ..moveTo(w - inset - len, inset)
          ..lineTo(w - inset, inset)
          ..lineTo(w - inset, inset + len),
        bracketPaint,
      );
      // Bottom-right
      canvas.drawPath(
        Path()
          ..moveTo(w - inset, h - inset - len)
          ..lineTo(w - inset, h - inset)
          ..lineTo(w - inset - len, h - inset),
        bracketPaint,
      );
      // Bottom-left
      canvas.drawPath(
        Path()
          ..moveTo(inset + len, h - inset)
          ..lineTo(inset, h - inset)
          ..lineTo(inset, h - inset - len),
        bracketPaint,
      );
    }

    // Handwritten signature stroke.
    final Paint strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.075
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Path signature = Path()
      ..moveTo(w * 0.20, h * 0.64)
      ..cubicTo(w * 0.26, h * 0.30, w * 0.36, h * 0.28, w * 0.42, h * 0.56)
      ..cubicTo(w * 0.47, h * 0.78, w * 0.55, h * 0.32, w * 0.64, h * 0.44)
      ..cubicTo(w * 0.71, h * 0.53, w * 0.68, h * 0.70, w * 0.79, h * 0.52);
    canvas.drawPath(signature, strokePaint);

    // Underline flourish.
    final Paint flourishPaint = Paint()
      ..color = strokeColor.withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.045
      ..strokeCap = StrokeCap.round;

    final Path flourish = Path()
      ..moveTo(w * 0.24, h * 0.76)
      ..cubicTo(w * 0.44, h * 0.86, w * 0.64, h * 0.82, w * 0.84, h * 0.68);
    canvas.drawPath(flourish, flourishPaint);
  }

  @override
  bool shouldRepaint(_LogoPainter oldDelegate) =>
      strokeColor != oldDelegate.strokeColor ||
      bracketColor != oldDelegate.bracketColor ||
      showBrackets != oldDelegate.showBrackets;
}
