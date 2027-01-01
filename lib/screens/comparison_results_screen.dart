import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/captured_signature.dart';
import '../models/comparison_arguments.dart';
import '../navigation/app_router.dart';
import '../services/app_analytics.dart';
import '../services/signature_comparison.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/verdict_style.dart';
import '../widgets/buttons.dart';
import '../widgets/metrics_card.dart';
import '../widgets/section_header.dart';
import '../widgets/status_chip.dart';
import '../widgets/surface_card.dart';

/// Results screen: the similarity percentage, verdict, red/blue difference
/// overlay, the three difference metrics, a plain-language explanation and
/// the action to run the comparison again.
class ComparisonResultsScreen extends StatelessWidget {
  const ComparisonResultsScreen({super.key, required this.arguments});

  final ComparisonArguments arguments;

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

  @override
  Widget build(BuildContext context) {
    final ComparisonResult result = arguments.result;
    final Color verdictColor = result.verdict.color;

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
            _DifferenceOverlay(
              result: result,
              signatureA: arguments.signatureA,
              signatureB: arguments.signatureB,
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Difference metrics'),
            DifferenceMetricsCard(
              shapeDifference: result.shapeDifferencePercent,
              sizeDifference: result.sizeDifferencePercent,
              positionDifference: result.positionDifferencePercent,
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Signatures compared'),
            _OriginalsCard(
              signatureA: arguments.signatureA,
              signatureB: arguments.signatureB,
            ),
            const SizedBox(height: 20),
            _ExplanationCard(
              verdict: result.verdict,
              explanation: result.verdict.explanation,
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
// Difference map, original tabs + legend
// ---------------------------------------------------------------------------

/// Which image the section is showing.
enum _DifferenceView { map, originalA, originalB }

class _DifferenceOverlay extends StatefulWidget {
  const _DifferenceOverlay({
    required this.result,
    required this.signatureA,
    required this.signatureB,
  });

  final ComparisonResult result;
  final CapturedSignature signatureA;
  final CapturedSignature signatureB;

  @override
  State<_DifferenceOverlay> createState() => _DifferenceOverlayState();
}

class _DifferenceOverlayState extends State<_DifferenceOverlay> {
  /// The map first: it is the section's reason to exist.
  _DifferenceView _view = _DifferenceView.map;

  @override
  void initState() {
    super.initState();
    // The map is the default tab, so opening the overlay shows it once;
    // switching back to it later is recorded in [_viewTab].
    unawaited(AppAnalytics.differenceMapViewed());
  }

  /// Shown with the map so nobody mistakes the generated colours for ink
  /// that was in the original photos.
  static const String _mapNote =
      'This is a generated comparison map. Colours highlight differences '
      'between the two signatures; they are not present in your original '
      'photos.';

  Uint8List get _shownBytes => switch (_view) {
    _DifferenceView.map => widget.result.differencePng,
    _DifferenceView.originalA => widget.signatureA.bytes,
    _DifferenceView.originalB => widget.signatureB.bytes,
  };

  String get _caption => switch (_view) {
    _DifferenceView.map => '',
    _DifferenceView.originalA =>
      'Signature A · ${widget.signatureA.source.label}',
    _DifferenceView.originalB =>
      'Signature B · ${widget.signatureB.source.label}',
  };

  /// Pill tab in the style of the history filter chips.
  Widget _viewTab(_DifferenceView view, String label) {
    final bool selected = _view == view;
    return InkWell(
      onTap: () {
        // Count only a genuine switch back to the map as a view; the
        // initial opening is recorded in initState.
        if (view == _DifferenceView.map && _view != view) {
          unawaited(AppAnalytics.differenceMapViewed());
        }
        setState(() => _view = view);
      },
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryBlueSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(
            color: selected ? AppColors.primaryBlue : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? AppColors.primaryBlue : AppColors.secondaryText,
          ),
        ),
      ),
    );
  }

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
    final bool showingMap = _view == _DifferenceView.map;

    return SurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _viewTab(_DifferenceView.map, 'Comparison map'),
              _viewTab(_DifferenceView.originalA, 'Signature A'),
              _viewTab(_DifferenceView.originalB, 'Signature B'),
            ],
          ),
          const SizedBox(height: 10),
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
                  _shownBytes,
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
          if (_caption.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _caption,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.secondaryText,
              ),
            ),
          ],
          if (showingMap) ...[
            const SizedBox(height: 8),
            Text(
              _mapNote,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: AppColors.secondaryText,
              ),
            ),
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
