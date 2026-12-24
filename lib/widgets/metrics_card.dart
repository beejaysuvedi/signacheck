import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'surface_card.dart';

/// The three difference metrics (shape, size, position) as labelled bars.
///
/// Shared by the results screen and the history record detail, so a
/// comparison reads the same wherever it is opened.
class DifferenceMetricsCard extends StatelessWidget {
  const DifferenceMetricsCard({
    super.key,
    required this.shapeDifference,
    required this.sizeDifference,
    required this.positionDifference,
  });

  /// Difference percentages, `0..100` — low is good.
  final int shapeDifference;
  final int sizeDifference;
  final int positionDifference;

  /// Difference percentages: low is good, high is bad.
  static Color deltaColor(int percent) {
    if (percent <= 30) return AppColors.success;
    if (percent <= 60) return AppColors.warning;
    return AppColors.error;
  }

  Widget _metricRow(String label, int percent) {
    final Color color = deltaColor(percent);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryText,
                  ),
                ),
              ),
              Text(
                '$percent% different',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: Container(
              height: 6,
              color: AppColors.divider,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: (percent / 100).clamp(0.02, 1.0),
                  heightFactor: 1,
                  child: Container(color: color),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
      child: Column(
        children: [
          _metricRow('Shape difference', shapeDifference),
          _metricRow('Size difference', sizeDifference),
          _metricRow('Position difference', positionDifference),
        ],
      ),
    );
  }
}
