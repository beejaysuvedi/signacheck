import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
import '../widgets/section_header.dart';
import '../widgets/status_chip.dart';
import '../widgets/surface_card.dart';

/// Reports tab: what the saved comparisons add up to — totals, verdict
/// mix, a seven-day similarity trend and a per-capture-method breakdown,
/// plus a text export of the same summary.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  @override
  void initState() {
    super.initState();
    HistoryStore.instance.ensureLoaded();
  }

  Future<void> _copyReport(List<ComparisonRecord> records) async {
    final String report = buildReport(records, now: Formatters.now());
    await Clipboard.setData(ClipboardData(text: report));
    unawaited(AppAnalytics.reportGenerated());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Report copied to the clipboard.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: HistoryStore.instance,
        builder: (BuildContext context, _) {
          final List<ComparisonRecord> records = HistoryStore.instance.records;

          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.sm,
              AppSpacing.page,
              AppSpacing.xl,
            ),
            children: [
              _Header(count: records.length),
              const SizedBox(height: 18),
              if (records.isEmpty)
                _EmptyState(
                  onStart: () =>
                      Navigator.of(context).pushNamed(AppRoutes.comparison),
                )
              else ...[
                _SummaryCards(records: records),
                const SizedBox(height: 24),
                const SectionHeader(title: 'Verdict breakdown'),
                _VerdictBreakdown(records: records),
                const SizedBox(height: 24),
                const SectionHeader(title: 'Similarity trend'),
                _TrendCard(records: records),
                const SizedBox(height: 24),
                const SectionHeader(title: 'By capture method'),
                _MethodBreakdown(records: records),
                const SizedBox(height: 24),
                const InfoBanner(
                  icon: Icons.insights_outlined,
                  title: 'What these numbers mean',
                  message:
                      'Similarity scores describe how alike two signatures '
                      'look — never whether one is genuine. Treat every '
                      'figure here as visual evidence only.',
                ),
                const SizedBox(height: 20),
                SecondaryButton(
                  label: 'Copy report',
                  icon: Icons.copy_rounded,
                  onPressed: () => _copyReport(records),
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
// Header + empty
// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  const _Header({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Reports',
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
              ? 'No data to report yet'
              : 'Based on $count saved comparison${count == 1 ? '' : 's'}',
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.secondaryText,
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              color: AppColors.cyanSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.insights_rounded,
              size: 32,
              color: AppColors.accentCyan,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const Text(
            'Nothing to report yet',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryText,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Once you run a few comparisons, this page will summarise '
            'scores, verdicts and trends across them.',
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
    );
  }
}

// ---------------------------------------------------------------------------
// Summary
// ---------------------------------------------------------------------------

class _SummaryCards extends StatelessWidget {
  const _SummaryCards({required this.records});

  final List<ComparisonRecord> records;

  @override
  Widget build(BuildContext context) {
    final ReportSummary summary = ReportSummary.of(records);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StatCard(
          label: 'Comparisons',
          value: '${summary.total}',
          caption: 'saved',
          color: AppColors.primaryBlue,
        ),
        const SizedBox(width: 10),
        _StatCard(
          label: 'Average score',
          value: '${summary.averageSimilarity}%',
          caption: 'similarity',
          color: summary.averageVerdict.color,
        ),
        const SizedBox(width: 10),
        _StatCard(
          label: 'Match rate',
          value: '${summary.matchRate}%',
          caption: '≥ similar',
          color: AppColors.success,
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.caption,
    required this.color,
  });

  final String label;
  final String value;
  final String caption;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 13),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.border),
          boxShadow: AppShadows.soft,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.secondaryText,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Verdict breakdown
// ---------------------------------------------------------------------------

class _VerdictBreakdown extends StatelessWidget {
  const _VerdictBreakdown({required this.records});

  final List<ComparisonRecord> records;

  @override
  Widget build(BuildContext context) {
    final ReportSummary summary = ReportSummary.of(records);

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: Container(
              height: 12,
              color: AppColors.divider,
              child: Row(
                children: [
                  for (final ComparisonVerdict verdict
                      in ComparisonVerdict.values)
                    if (summary.countFor(verdict) > 0)
                      Expanded(
                        flex: summary.countFor(verdict),
                        child: Container(
                          height: 12,
                          color: verdict.color,
                        ),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final ComparisonVerdict verdict in ComparisonVerdict.values) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: verdict.color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      verdict.label,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryText,
                      ),
                    ),
                  ),
                  Text(
                    '${summary.countFor(verdict)}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryText,
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: Text(
                      '${summary.shareFor(verdict)}%',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Trend
// ---------------------------------------------------------------------------

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.records});

  final List<ComparisonRecord> records;

  static const List<String> _weekdays = <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  @override
  Widget build(BuildContext context) {
    final DateTime today = DateTime(
      Formatters.now().year,
      Formatters.now().month,
      Formatters.now().day,
    );
    final List<_DayBucket> buckets = List<_DayBucket>.generate(7, (int index) {
      final DateTime day = today.subtract(Duration(days: 6 - index));
      final List<double> scores = records
          .where((ComparisonRecord record) => _sameDay(record.dateTime, day))
          .map((ComparisonRecord record) => record.similarity)
          .toList(growable: false);
      return _DayBucket(day: day, today: today, scores: scores);
    });

    const double chartHeight = 84;

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final _DayBucket bucket in buckets)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      children: [
                        Text(
                          bucket.average == null
                              ? ''
                              : '${bucket.average!.round()}%',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.secondaryText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          height: bucket.average == null
                              ? 4
                              : (bucket.average! / 100 * chartHeight)
                                        .clamp(6.0, chartHeight),
                          decoration: BoxDecoration(
                            color: bucket.average == null
                                ? AppColors.divider
                                : AppColors.primaryBlue,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _weekdays[bucket.day.weekday - 1],
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: bucket.isToday
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: bucket.isToday
                                ? AppColors.primaryBlue
                                : AppColors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Average similarity of the comparisons run each day (last '
            '7 days). Days without comparisons stay empty.',
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: AppColors.secondaryText,
            ),
          ),
        ],
      ),
    );
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

class _DayBucket {
  const _DayBucket({
    required this.day,
    required this.today,
    required this.scores,
  });

  final DateTime day;
  final DateTime today;
  final List<double> scores;

  double? get average => scores.isEmpty
      ? null
      : scores.reduce((double a, double b) => a + b) / scores.length;

  bool get isToday =>
      day.year == today.year &&
      day.month == today.month &&
      day.day == today.day;
}

// ---------------------------------------------------------------------------
// Method breakdown
// ---------------------------------------------------------------------------

class _MethodBreakdown extends StatelessWidget {
  const _MethodBreakdown({required this.records});

  final List<ComparisonRecord> records;

  @override
  Widget build(BuildContext context) {
    final List<MethodStat> stats = MethodStat.group(records);

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < stats.length; i++) ...[
            if (i > 0) const Divider(height: 22),
            _MethodRow(stat: stats[i]),
          ],
        ],
      ),
    );
  }
}

class _MethodRow extends StatelessWidget {
  const _MethodRow({required this.stat});

  final MethodStat stat;

  @override
  Widget build(BuildContext context) {
    final double share = stat.share;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  stat.method,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryText,
                  ),
                ),
              ),
              Text(
                '${stat.count} ×',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondaryText,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${stat.averageSimilarity.round()}% avg',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primaryBlue,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: Container(
              height: 6,
              color: AppColors.divider,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: share.clamp(0.03, 1.0),
                  heightFactor: 1,
                  child: Container(color: AppColors.accentCyan),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Aggregation + export (pure, unit-tested)
// ---------------------------------------------------------------------------

/// Numbers the summary cards, the breakdowns and the export share.
class ReportSummary {
  const ReportSummary({
    required this.total,
    required this.averageSimilarity,
    required this.averageVerdict,
    required this.counts,
  });

  final int total;
  final int averageSimilarity;
  final ComparisonVerdict averageVerdict;
  final Map<ComparisonVerdict, int> counts;

  factory ReportSummary.of(List<ComparisonRecord> records) {
    final Map<ComparisonVerdict, int> counts = {
      for (final ComparisonVerdict verdict in ComparisonVerdict.values)
        verdict: 0,
    };
    if (records.isEmpty) {
      return const ReportSummary(
        total: 0,
        averageSimilarity: 0,
        averageVerdict: ComparisonVerdict.different,
        counts: {},
      );
    }

    double total = 0;
    for (final ComparisonRecord record in records) {
      total += record.similarity;
      counts[record.verdict] = (counts[record.verdict] ?? 0) + 1;
    }

    final int average = (total / records.length).round();
    return ReportSummary(
      total: records.length,
      averageSimilarity: average,
      averageVerdict: ComparisonVerdict.fromScore(average),
      counts: counts,
    );
  }

  int countFor(ComparisonVerdict verdict) => counts[verdict] ?? 0;

  /// Percentage of records with this verdict, rounded.
  int shareFor(ComparisonVerdict verdict) => total == 0
      ? 0
      : (countFor(verdict) * 100 / total).round();

  /// Very similar + Similar — the "clear match" share.
  int get matchRate {
    if (total == 0) return 0;
    final int matched =
        countFor(ComparisonVerdict.verySimilar) +
        countFor(ComparisonVerdict.similar);
    return (matched * 100 / total).round();
  }
}

/// Capture-method grouping used by the breakdown and the export.
class MethodStat {
  const MethodStat({
    required this.method,
    required this.count,
    required this.averageSimilarity,
    required this.share,
  });

  final String method;
  final int count;
  final double averageSimilarity;
  final double share;

  static List<MethodStat> group(List<ComparisonRecord> records) {
    if (records.isEmpty) return const <MethodStat>[];

    final Map<String, List<double>> byMethod = <String, List<double>>{};
    for (final ComparisonRecord record in records) {
      byMethod
          .putIfAbsent(record.method, () => <double>[])
          .add(record.similarity);
    }

    final List<MethodStat> stats = byMethod.entries
        .map((MapEntry<String, List<double>> entry) {
          final List<double> scores = entry.value;
          final double average =
              scores.reduce((double a, double b) => a + b) / scores.length;
          return MethodStat(
            method: entry.key,
            count: scores.length,
            averageSimilarity: average,
            share: scores.length / records.length,
          );
        })
        .toList(growable: false);

    stats.sort((MethodStat a, MethodStat b) => b.count.compareTo(a.count));
    return stats;
  }
}

/// Plain-text version of the reports screen, for the clipboard export.
String buildReport(
  List<ComparisonRecord> records, {
  required DateTime now,
}) {
  final ReportSummary summary = ReportSummary.of(records);
  final StringBuffer buffer = StringBuffer()
    ..writeln('SignaCheck comparison report')
    ..writeln('Generated: ${Formatters.dateTime(now)}')
    ..writeln('')
    ..writeln('Comparisons: ${summary.total}')
    ..writeln('Average similarity: ${summary.averageSimilarity}%')
    ..writeln('Match rate (Very similar + Similar): ${summary.matchRate}%')
    ..writeln('')
    ..writeln('Verdicts:');

  for (final ComparisonVerdict verdict in ComparisonVerdict.values) {
    buffer.writeln(
      '  ${verdict.label}: ${summary.countFor(verdict)} '
      '(${summary.shareFor(verdict)}%)',
    );
  }

  buffer
    ..writeln('')
    ..writeln('By capture method:');
  for (final MethodStat stat in MethodStat.group(records)) {
    buffer.writeln(
      '  ${stat.method}: ${stat.count} comparisons, '
      '${stat.averageSimilarity.round()}% average',
    );
  }

  buffer
    ..writeln('')
    ..writeln('Recent comparisons:');
  for (final ComparisonRecord record in records.take(10)) {
    buffer.writeln(
      '  ${record.id} · ${Formatters.dateTime(record.dateTime)} · '
      '${record.verdict.label} · ${record.similarityPercent}% · '
      '${record.method}',
    );
  }

  buffer
    ..writeln('')
    ..writeln(
      'Similarity measures visual resemblance only and never proves that '
      'a signature is genuine.',
    );

  return buffer.toString();
}
