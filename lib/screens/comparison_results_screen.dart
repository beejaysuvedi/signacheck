import 'package:flutter/material.dart';

import '../models/captured_signature.dart';
import '../models/comparison_arguments.dart';
import '../navigation/app_router.dart';
import '../services/signature_comparison.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../widgets/buttons.dart';
import '../widgets/section_header.dart';
import '../widgets/status_chip.dart';
import '../widgets/surface_card.dart';

/// Results screen: the similarity percentage, verdict, red/blue difference
/// overlay, the three difference metrics, a plain-language explanation and
/// the action to run the comparison again.
class ComparisonResultsScreen extends StatelessWidget {
  const ComparisonResultsScreen({super.key, required this.arguments});

  final ComparisonArguments arguments;

  // -------------------------------------------------------------------------
  // Verdict presentation
  // -------------------------------------------------------------------------

  static Color _verdictColor(ComparisonVerdict verdict) => switch (verdict) {
    ComparisonVerdict.verySimilar => AppColors.success,
    ComparisonVerdict.similar => AppColors.primaryBlue,
    ComparisonVerdict.somewhatSimilar => AppColors.warning,
    ComparisonVerdict.different => AppColors.error,
  };

  static String _explanation(ComparisonVerdict verdict) => switch (verdict) {
    ComparisonVerdict.verySimilar =>
      'The two signatures align closely in shape, size and placement. '
          'Visual similarity alone never proves that a signature is genuine.',
    ComparisonVerdict.similar =>
      'The signatures share most of their shape and proportions, with a few '
          'differences worth a closer look.',
    ComparisonVerdict.somewhatSimilar =>
      'The signatures share some traits but differ noticeably. Treat this '
          'as a weak visual resemblance only.',
    ComparisonVerdict.different =>
      'The signatures look substantially different in shape or placement — '
          'very little of the ink overlaps after alignment.',
  };

  /// Difference percentages: low is good, high is bad.
  static Color _deltaColor(int percent) {
    if (percent <= 30) return AppColors.success;
    if (percent <= 60) return AppColors.warning;
    return AppColors.error;
  }

  void _compareAgain(BuildContext context) {
    Navigator.of(context).popUntil(
      (Route<dynamic> route) => route.settings.name == AppRoutes.comparison,
    );
  }

  void _backHome(BuildContext context) {
    Navigator.of(context).popUntil(
      (Route<dynamic> route) => route.settings.name == AppRoutes.shell,
    );
  }

  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final ComparisonResult result = arguments.result;
    final Color verdictColor = _verdictColor(result.verdict);

    return Scaffold(
      appBar: AppBar(title: const Text('Comparison Results')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.sm,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            _ResultHero(result: result, color: verdictColor),
            const SizedBox(height: 14),
            const InfoBanner(
              icon: Icons.shield_outlined,
              title: 'Similarity is not proof',
              message:
                  'This score measures visual resemblance only. It cannot '
                  'confirm that a signature is genuine, forged or authorized.',
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Where they differ'),
            _DifferenceOverlay(result: result),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Difference metrics'),
            _MetricsCard(result: result),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Signatures compared'),
            _OriginalsCard(
              signatureA: arguments.signatureA,
              signatureB: arguments.signatureB,
            ),
            const SizedBox(height: 20),
            _ExplanationCard(
              verdict: result.verdict,
              explanation: _explanation(result.verdict),
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              label: 'Compare again',
              icon: Icons.refresh_rounded,
              onPressed: () => _compareAgain(context),
            ),
            const SizedBox(height: 12),
            SecondaryButton(
              label: 'Back to home',
              icon: Icons.home_outlined,
              onPressed: () => _backHome(context),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Hero result
// ---------------------------------------------------------------------------

class _ResultHero extends StatelessWidget {
  const _ResultHero({required this.result, required this.color});

  final ComparisonResult result;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        children: [
          StatusChip(label: result.verdict.label, color: color),
          const SizedBox(height: 12),
          Text(
            '${result.similarityPercent}%',
            style: TextStyle(
              fontSize: 46,
              height: 1.05,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.2,
              color: color,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Visual similarity',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: AppColors.secondaryText,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Difference overlay + legend
// ---------------------------------------------------------------------------

class _DifferenceOverlay extends StatelessWidget {
  const _DifferenceOverlay({required this.result});

  final ComparisonResult result;

  Widget _legendRow(Color color, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 9),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.primaryText,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 132,
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: AppColors.divider),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Center(
                child: Image.memory(
                  result.differencePng,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    size: 28,
                    color: AppColors.secondaryText,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _legendRow(
            const Color(ComparisonResult.overlayAOnlyColor),
            'Only in signature A',
          ),
          _legendRow(
            const Color(ComparisonResult.overlayBOnlyColor),
            'Only in signature B',
          ),
          _legendRow(
            const Color(ComparisonResult.overlayBothColor),
            'In both signatures',
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Metrics
// ---------------------------------------------------------------------------

class _MetricsCard extends StatelessWidget {
  const _MetricsCard({required this.result});

  final ComparisonResult result;

  Widget _metricRow(String label, int percent) {
    final Color color = ComparisonResultsScreen._deltaColor(percent);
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
          _metricRow('Shape difference', result.shapeDifferencePercent),
          _metricRow('Size difference', result.sizeDifferencePercent),
          _metricRow('Position difference', result.positionDifferencePercent),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Originals
// ---------------------------------------------------------------------------

class _OriginalsCard extends StatelessWidget {
  const _OriginalsCard({
    required this.signatureA,
    required this.signatureB,
  });

  final CapturedSignature signatureA;
  final CapturedSignature signatureB;

  Widget _thumb(CapturedSignature signature, String slot) {
    return Expanded(
      child: SurfaceCard(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 74,
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(color: AppColors.divider),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: Image.memory(
                  signature.bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    size: 22,
                    color: AppColors.secondaryText,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$slot · ${signature.source.label}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _thumb(signatureA, 'A'),
        const SizedBox(width: 10),
        _thumb(signatureB, 'B'),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Explanation
// ---------------------------------------------------------------------------

class _ExplanationCard extends StatelessWidget {
  const _ExplanationCard({required this.verdict, required this.explanation});

  final ComparisonVerdict verdict;
  final String explanation;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'What this means',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryText,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            explanation,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: AppColors.secondaryText,
            ),
          ),
        ],
      ),
    );
  }
}
