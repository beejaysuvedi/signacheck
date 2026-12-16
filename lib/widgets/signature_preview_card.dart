import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'surface_card.dart';

/// Shared preview for captured signatures: a light, bordered "well" that
/// shows the image (contained) with an optional footer row underneath —
/// used by both the draw and upload screens.
class SignaturePreviewCard extends StatelessWidget {
  const SignaturePreviewCard({
    super.key,
    required this.image,
    this.height = 160,
    this.footer,
  });

  /// The image widget to display, e.g. `Image.memory(bytes)`.
  final Widget image;

  /// Height of the image well.
  final double height;

  /// Optional row under the well (status chip, labels, ...).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: height,
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: AppColors.divider),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Center(child: image),
            ),
          ),
          if (footer != null) ...[
            const SizedBox(height: 10),
            footer!,
          ],
        ],
      ),
    );
  }
}
