import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/app_assets.dart';
import 'app_logo.dart';

/// The SignaCheck app icon rendered from the bundled brand asset.
///
/// The icon ships as a JPEG (white corners), so it is clipped to a rounded
/// square whose radius matches the artwork's own rounding — this removes the
/// white corners and lets the icon sit cleanly on any background.
class BrandLogo extends StatelessWidget {
  const BrandLogo({
    super.key,
    this.size = 48,
    this.shadow = false,
  });

  final double size;

  /// Adds a soft drop shadow — useful when the icon sits on a same-coloured
  /// background (e.g. the navy splash screen).
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final double radius = size * 0.2;

    final Widget image = Image.asset(
      AppAssets.appIcon,
      width: size,
      height: size,
      fit: BoxFit.cover,
      // If the asset is missing the hand-painted logo keeps the UI intact.
      errorBuilder: (_, _, _) => AppLogo(
        size: size,
        strokeColor: Colors.white,
        bracketColor: AppColors.accentCyan,
      ),
    );

    final Widget clipped = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: image,
    );

    if (!shadow) {
      return SizedBox(width: size, height: size, child: clipped);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(
            color: Colors.black38,
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: clipped,
    );
  }
}
