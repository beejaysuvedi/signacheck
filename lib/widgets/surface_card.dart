import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Standard content card: white surface, 18px radius, hairline border and
/// one shared soft shadow.
///
/// When [onTap] is provided the card becomes pressable and shows a ripple
/// that stays inside the rounded corners.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.color = AppColors.surface,
    this.borderColor = AppColors.border,
    this.radius = AppRadius.lg,
    this.shadow = AppShadows.soft,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color borderColor;
  final double radius;
  final List<BoxShadow> shadow;
  final VoidCallback? onTap;

  BoxDecoration get _decoration => BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor),
        boxShadow: shadow,
      );

  @override
  Widget build(BuildContext context) {
    if (onTap == null) {
      return Container(
        width: double.infinity,
        padding: padding,
        decoration: _decoration,
        child: child,
      );
    }

    // Ink decoration + InkWell share the same Material so the ripple is
    // painted above the card background but clipped to its shape.
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: _decoration,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: Padding(
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}
