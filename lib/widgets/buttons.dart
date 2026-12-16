import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Full-width primary action button.
///
/// Wraps `FilledButton` so every primary action in the app shares the same
/// height, radius, typography and press behaviour.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.color = AppColors.primaryBlue,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Shows a small spinner and blocks input (used by async actions).
  final bool loading;

  /// When true the button fills the available width.
  final bool expand;

  final Color color;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null && !loading;

    final Widget child = loading
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: Colors.white,
            ),
          )
        : Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (icon != null) ...[
                const SizedBox(width: 8),
                Icon(icon, size: 19),
              ],
            ],
          );

    final ButtonStyle style = FilledButton.styleFrom(
      backgroundColor: color,
      disabledBackgroundColor: color.withValues(alpha: 0.4),
      foregroundColor: Colors.white,
      shadowColor: color.withValues(alpha: 0.35),
      elevation: enabled ? 6 : 0,
    );

    return FilledButton(
      onPressed: loading ? null : onPressed,
      style: style,
      child: child,
    );
  }
}

/// Secondary (outlined) action, used next to primary buttons.
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.primaryText,
        side: const BorderSide(color: AppColors.border),
        elevation: 0,
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (icon != null) ...[
            const SizedBox(width: 8),
            Icon(icon, size: 19),
          ],
        ],
      ),
    );
  }
}
