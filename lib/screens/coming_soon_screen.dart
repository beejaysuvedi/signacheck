import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../widgets/buttons.dart';
import '../widgets/surface_card.dart';

/// Friendly placeholder shown for screens that belong to a later phase.
///
/// It exists so no button in the app is dead-ended while the UI is being
/// built screen by screen.
class ComingSoonScreen extends StatelessWidget {
  const ComingSoonScreen({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Expanded(
                child: Center(
                  child: SurfaceCard(
                    padding: EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.xl,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _PlaceholderMark(),
                        SizedBox(height: AppSpacing.lg),
                        Text(
                          'Coming in the next phase',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryText,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'This screen is part of the SignaCheck roadmap and '
                          'will be fully designed next. Navigation already '
                          'works, so nothing else needs to change.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.55,
                            color: AppColors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SecondaryButton(
                label: 'Back to dashboard',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaceholderMark extends StatelessWidget {
  const _PlaceholderMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      height: 72,
      decoration: const BoxDecoration(
        color: AppColors.primaryBlueSoft,
        shape: BoxShape.circle,
      ),
      child: const Icon(
        Icons.auto_awesome_motion_rounded,
        size: 32,
        color: AppColors.primaryBlue,
      ),
    );
  }
}
