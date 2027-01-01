import 'dart:async';

import 'package:flutter/material.dart';

import '../models/comparison_record.dart';
import '../navigation/app_router.dart';
import '../services/app_analytics.dart';
import '../services/history_store.dart';
import '../services/signature_comparison.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/verdict_style.dart';
import '../utils/formatters.dart';
import '../widgets/buttons.dart';
import '../widgets/status_chip.dart';
import '../widgets/surface_card.dart';

/// History tab: every comparison that has been run, newest first, with
/// verdict filters and a route into the record detail.
///
/// Reads from [HistoryStore], so it shows real results as soon as the
/// comparison screen records them — and an honest empty state before
/// that.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  ComparisonVerdict? _filter;

  @override
  void initState() {
    super.initState();
    HistoryStore.instance.ensureLoaded();
    unawaited(AppAnalytics.comparisonHistoryViewed());
  }

  Future<void> _confirmClear(BuildContext context) async {
    final bool confirmed =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Clear history?'),
            content: const Text(
              'This deletes every saved comparison on this device. '
              'It cannot be undone.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text(
                  'Clear',
                  style: TextStyle(color: AppColors.error),
                ),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirmed || !mounted) return;
    await HistoryStore.instance.clear();
  }

  void _openDetail(ComparisonRecord record) {
    Navigator.of(context).pushNamed(
      AppRoutes.historyDetail,
      arguments: record,
    );
  }

  void _startComparison() {
    Navigator.of(context).pushNamed(AppRoutes.comparison);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: HistoryStore.instance,
        builder: (BuildContext context, _) {
          final HistoryStore store = HistoryStore.instance;
          final List<ComparisonRecord> all = store.records;
          final List<ComparisonRecord> visible = _filter == null
              ? all
              : all
                    .where(
                      (ComparisonRecord record) => record.verdict == _filter,
                    )
                    .toList(growable: false);

          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.sm,
              AppSpacing.page,
              AppSpacing.xl,
            ),
            children: [
              _Header(
                count: all.length,
                onClear: all.isEmpty ? null : () => _confirmClear(context),
              ),
              if (all.isNotEmpty) ...[
                const SizedBox(height: 4),
                _FilterBar(
                  selected: _filter,
                  onSelected: (ComparisonVerdict? value) {
                    setState(() => _filter = value);
                  },
                ),
                const SizedBox(height: 16),
              ],
              if (all.isEmpty)
                _EmptyState(onStart: _startComparison)
              else if (visible.isEmpty)
                const _FilteredEmptyState()
              else
                for (final ComparisonRecord record in visible) ...[
                  _HistoryTile(record: record, onTap: () => _openDetail(record)),
                  const SizedBox(height: 10),
                ],
              if (all.isNotEmpty) ...[
                const SizedBox(height: 14),
                const InfoBanner(
                  icon: Icons.shield_outlined,
                  title: 'Saved on this device only',
                  message:
                      'History never leaves your phone. Clearing it removes '
                      'the stored previews too.',
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Header + filters
// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  const _Header({required this.count, required this.onClear});

  final int count;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'History',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: AppColors.primaryText,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                count == 0
                    ? 'Nothing saved yet'
                    : '$count comparison${count == 1 ? '' : 's'} saved',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.secondaryText,
                ),
              ),
            ],
          ),
        ),
        if (onClear != null)
          TextButton(
            onPressed: onClear,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.error,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 40),
            ),
            child: const Text('Clear'),
          ),
      ],
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.selected, required this.onSelected});

  final ComparisonVerdict? selected;
  final ValueChanged<ComparisonVerdict?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FilterChip(
            label: 'All',
            selected: selected == null,
            color: AppColors.primaryBlue,
            onTap: () => onSelected(null),
          ),
          for (final ComparisonVerdict verdict in ComparisonVerdict.values) ...[
            const SizedBox(width: 8),
            _FilterChip(
              label: verdict.label,
              selected: selected == verdict,
              color: verdict.color,
              onTap: () => onSelected(selected == verdict ? null : verdict),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.12) : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(
            color: selected ? color : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? color : AppColors.secondaryText,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// List
// ---------------------------------------------------------------------------

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.record, required this.onTap});

  final ComparisonRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          _Thumbnail(record: record),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatusChip(label: record.verdict.label, color: record.verdict.color),
                const SizedBox(height: 7),
                Text(
                  'Comparison ${record.id}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${Formatters.dateTime(record.dateTime)}  ·  '
                  '${record.method}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.secondaryText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${record.similarityPercent}%',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: record.verdict.color,
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.record});

  final ComparisonRecord record;

  @override
  Widget build(BuildContext context) {
    const double size = 46;

    if (!record.hasPreviews) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: AppColors.primaryBlueSoft,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: const Icon(
          Icons.compare_arrows_rounded,
          size: 20,
          color: AppColors.primaryBlue,
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Container(
        width: size,
        height: size,
        color: AppColors.background,
        child: Image.memory(
          record.signatureA!,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const Icon(
            Icons.image_outlined,
            size: 20,
            color: AppColors.secondaryText,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Empty states
// ---------------------------------------------------------------------------

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: SurfaceCard(
        child: Column(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                color: AppColors.primaryBlueSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.history_toggle_off_rounded,
                size: 32,
                color: AppColors.primaryBlue,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            const Text(
              'No comparisons yet',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryText,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Run your first comparison and it will show up here with its '
              'score, verdict and previews — kept on this device only.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.55,
                color: AppColors.secondaryText,
              ),
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              label: 'Start a comparison',
              icon: Icons.compare_arrows_rounded,
              expand: false,
              onPressed: onStart,
            ),
          ],
        ),
      ),
    );
  }
}

class _FilteredEmptyState extends StatelessWidget {
  const _FilteredEmptyState();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 40),
      child: Center(
        child: Text(
          'No comparisons with this verdict yet.',
          style: TextStyle(
            fontSize: 13.5,
            color: AppColors.secondaryText,
          ),
        ),
      ),
    );
  }
}
