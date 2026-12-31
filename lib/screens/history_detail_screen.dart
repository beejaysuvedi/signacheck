import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/comparison_record.dart';
import '../navigation/app_router.dart';
import '../services/history_store.dart';
import '../services/signature_comparison.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/verdict_style.dart';
import '../utils/formatters.dart';
import '../widgets/buttons.dart';
import '../widgets/metrics_card.dart';
import '../widgets/section_header.dart';
import '../widgets/status_chip.dart';
import '../widgets/surface_card.dart';

/// One saved comparison, reopened from the history tab: verdict and score,
/// the difference overlay (when it was kept), the three metrics, the two
/// signature previews and the actions to run or delete it.
class HistoryDetailScreen extends StatefulWidget {
  const HistoryDetailScreen({super.key, required this.record});

  final ComparisonRecord record;

  @override
  State<HistoryDetailScreen> createState() => _HistoryDetailScreenState();
}

class _HistoryDetailScreenState extends State<HistoryDetailScreen> {
  Future<void> _confirmDelete(BuildContext context) async {
    final bool confirmed =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Delete this comparison?'),
            content: const Text(
              'The record and its stored previews are removed from this '
              'device.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text(
                  'Delete',
                  style: TextStyle(color: AppColors.error),
                ),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirmed) return;
    await HistoryStore.instance.remove(widget.record.id);
    if (!context.mounted) return;
    Navigator.of(context).pop();
  }

  void _compareAgain(BuildContext context) {
    Navigator.of(context).popUntil(
      (Route<dynamic> route) => route.settings.name == AppRoutes.shell,
    );
    Navigator.of(context).pushNamed(AppRoutes.comparison);
  }

  @override
  Widget build(BuildContext context) {
    final ComparisonRecord record = widget.record;

    return Scaffold(
      appBar: AppBar(title: Text('Comparison ${record.id}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.sm,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            _RecordHero(record: record),
            const SizedBox(height: 14),
            const InfoBanner(
              icon: Icons.shield_outlined,
              title: 'Similarity is not proof',
              message:
                  'This score measures visual resemblance only. It cannot '
                  'confirm that a signature is genuine, forged or authorized.',
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Difference metrics'),
            DifferenceMetricsCard(
              shapeDifference: record.shapeDifference,
              sizeDifference: record.sizeDifference,
              positionDifference: record.positionDifference,
            ),
            const SizedBox(height: 20),
            if (record.differencePng != null) ...[
              const SectionHeader(title: 'Where they differed'),
              _OverlayCard(png: record.differencePng!),
              const SizedBox(height: 20),
            ],
            const SectionHeader(title: 'Signatures compared'),
            _PreviewsCard(record: record),
            const SizedBox(height: 20),
            _ExplanationCard(record: record),
            const SizedBox(height: 20),
            _DetailsCard(record: record),
            const SizedBox(height: 24),
            PrimaryButton(
              label: 'Compare again',
              icon: Icons.refresh_rounded,
              onPressed: () => _compareAgain(context),
            ),
            const SizedBox(height: 12),
            SecondaryButton(
              label: 'Back to history',
              icon: Icons.history_rounded,
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => _confirmDelete(context),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.error,
                minimumSize: const Size.fromHeight(44),
              ),
              child: const Text('Delete this record'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Hero
// ---------------------------------------------------------------------------

class _RecordHero extends StatelessWidget {
  const _RecordHero({required this.record});

  final ComparisonRecord record;

  @override
  Widget build(BuildContext context) {
    final Color color = record.verdict.color;

    return SurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        children: [
          StatusChip(label: record.verdict.label, color: color),
          const SizedBox(height: 12),
          Text(
            '${record.similarityPercent}%',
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
          const SizedBox(height: 14),
          Text(
            record.verdict.shortDescription,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Overlay
// ---------------------------------------------------------------------------

class _OverlayCard extends StatelessWidget {
  const _OverlayCard({required this.png});

  final Uint8List png;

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
                  png,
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
          const Wrap(
            spacing: 14,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _LegendSwatch(
                color: Color(ComparisonResult.overlayAOnlyColor),
                label: 'Only in A',
              ),
              _LegendSwatch(
                color: Color(ComparisonResult.overlayBOnlyColor),
                label: 'Only in B',
              ),
              _LegendSwatch(
                color: Color(ComparisonResult.overlayBothColor),
                label: 'In both',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.primaryText,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Previews
// ---------------------------------------------------------------------------

class _PreviewsCard extends StatelessWidget {
  const _PreviewsCard({required this.record});

  final ComparisonRecord record;

  Widget _thumb(Uint8List bytes, String slot) {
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
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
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
              slot,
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
    if (!record.hasPreviews) {
      return const InfoBanner(
        icon: Icons.visibility_off_outlined,
        title: 'Previews were not kept',
        message:
            'This record was saved without signature images, so only the '
            'scores are available.',
        color: AppColors.secondaryText,
        background: AppColors.divider,
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _thumb(record.signatureA!, 'Signature A'),
        const SizedBox(width: 10),
        _thumb(record.signatureB!, 'Signature B'),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Explanation + meta
// ---------------------------------------------------------------------------

class _ExplanationCard extends StatelessWidget {
  const _ExplanationCard({required this.record});

  final ComparisonRecord record;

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
            record.verdict.explanation,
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

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({required this.record});

  final ComparisonRecord record;

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.secondaryText,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryText,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row('Record', record.id),
          _row('Compared on', Formatters.dateTime(record.dateTime)),
          _row('Captured with', record.method),
          _row('Engine', record.engine),
        ],
      ),
    );
  }
}
