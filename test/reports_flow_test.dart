import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';
import 'package:signacheck/models/comparison_record.dart';
import 'package:signacheck/screens/reports_screen.dart';
import 'package:signacheck/services/history_store.dart';
import 'package:signacheck/services/signature_comparison.dart';
import 'package:signacheck/utils/formatters.dart';

import 'helpers/login_helper.dart';
import 'helpers/test_storage.dart';

/// Reports tab: the empty state, the summary matching the saved records,
/// live updates when a comparison is saved, the seven-day trend, the
/// clipboard export — plus the pure aggregation helpers the screen uses.
void main() {
  // Per test: an in-memory store plus fresh settings/history loads, so
  // every storage future belongs to the current test's zone (see
  // helpers/test_storage.dart).
  setUp(primeStorage);

  // The trend and the report export read the wall clock through
  // Formatters.now; pin it so the seven-day window and the "Generated:"
  // line are deterministic.
  final DateTime Function() realNow = Formatters.now;
  setUp(() => Formatters.now = () => DateTime(2026, 12, 25, 10, 0));
  tearDown(() => Formatters.now = realNow);

  ComparisonRecord makeRecord({
    required String id,
    required ComparisonVerdict verdict,
    required double similarity,
    String method = 'Drawn',
    DateTime? when,
  }) {
    return ComparisonRecord(
      id: id,
      dateTime: when ?? DateTime(2026, 12, 20, 10, 30),
      verdict: verdict,
      similarity: similarity,
      method: method,
      shapeDifference: 6,
      sizeDifference: 4,
      positionDifference: 2,
    );
  }

  /// Two comparisons today (96 + 82) and one three days ago (40):
  /// total 3, average 73%, match rate 67%, Drawn 2x / Uploaded 1x.
  List<ComparisonRecord> seedRecords() => <ComparisonRecord>[
        makeRecord(
          id: 'SC-6001',
          verdict: ComparisonVerdict.verySimilar,
          similarity: 96,
          method: 'Drawn',
          when: DateTime(2026, 12, 25, 9, 15),
        ),
        makeRecord(
          id: 'SC-6002',
          verdict: ComparisonVerdict.similar,
          similarity: 82,
          method: 'Uploaded',
          when: DateTime(2026, 12, 25, 8, 0),
        ),
        makeRecord(
          id: 'SC-6003',
          verdict: ComparisonVerdict.different,
          similarity: 40,
          method: 'Drawn',
          when: DateTime(2026, 12, 22, 16, 45),
        ),
      ];

  Future<void> pumpToDashboard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();
    await completeLogin(tester);
  }

  Future<void> openReports(WidgetTester tester) async {
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
  }

  // ---------------------------------------------------------------------------
  // Pure aggregation (unit)
  // ---------------------------------------------------------------------------

  test('ReportSummary averages scores, counts verdicts and rates matches', () {
    final ReportSummary summary = ReportSummary.of(seedRecords());

    expect(summary.total, 3);
    expect(summary.averageSimilarity, 73); // (96 + 82 + 40) / 3
    expect(summary.averageVerdict, ComparisonVerdict.somewhatSimilar);
    expect(summary.matchRate, 67); // 1 very similar + 1 similar of 3

    expect(summary.countFor(ComparisonVerdict.verySimilar), 1);
    expect(summary.countFor(ComparisonVerdict.similar), 1);
    expect(summary.countFor(ComparisonVerdict.somewhatSimilar), 0);
    expect(summary.countFor(ComparisonVerdict.different), 1);

    expect(summary.shareFor(ComparisonVerdict.verySimilar), 33);
    expect(summary.shareFor(ComparisonVerdict.different), 33);
    expect(summary.shareFor(ComparisonVerdict.somewhatSimilar), 0);
  });

  test('ReportSummary of an empty list is all zeros', () {
    final ReportSummary summary = ReportSummary.of(const <ComparisonRecord>[]);

    expect(summary.total, 0);
    expect(summary.averageSimilarity, 0);
    expect(summary.matchRate, 0);
    expect(summary.countFor(ComparisonVerdict.similar), 0);
    expect(summary.shareFor(ComparisonVerdict.similar), 0);
  });

  test('MethodStat groups by capture method, largest first', () {
    final List<MethodStat> stats = MethodStat.group(seedRecords());

    expect(stats, hasLength(2));
    expect(stats.first.method, 'Drawn');
    expect(stats.first.count, 2);
    expect(stats.first.averageSimilarity, closeTo(68.0, 0.001)); // (96+40)/2
    expect(stats.first.share, closeTo(2 / 3, 0.001));

    expect(stats.last.method, 'Uploaded');
    expect(stats.last.count, 1);
    expect(stats.last.averageSimilarity, closeTo(82.0, 0.001));

    expect(MethodStat.group(const <ComparisonRecord>[]), isEmpty);
  });

  test('buildReport renders every section of the export', () {
    final String report = buildReport(
      seedRecords(),
      now: DateTime(2026, 12, 25, 10, 0),
    );

    expect(report, contains('SignaCheck comparison report'));
    expect(report, contains('Generated: 25 Dec 2026, 10:00 AM'));
    expect(report, contains('Comparisons: 3'));
    expect(report, contains('Average similarity: 73%'));
    expect(report, contains('Match rate (Very similar + Similar): 67%'));
    expect(report, contains('Very similar: 1 (33%)'));
    expect(report, contains('Somewhat similar: 0 (0%)'));
    expect(report, contains('Different: 1 (33%)'));
    expect(report, contains('Drawn: 2 comparisons, 68% average'));
    expect(report, contains('Uploaded: 1 comparisons, 82% average'));
    expect(report, contains('SC-6001 · ')); // recent-comparison listing
    expect(report, contains('never proves'));
  });

  // ---------------------------------------------------------------------------
  // Screen (widget)
  // ---------------------------------------------------------------------------

  testWidgets('Reports start empty and offer the first comparison',
      (WidgetTester tester) async {
    await pumpToDashboard(tester);
    await openReports(tester);

    expect(find.text('No data to report yet'), findsOneWidget);
    expect(find.text('Nothing to report yet'), findsOneWidget);
    expect(find.text('Verdict breakdown'), findsNothing);
    expect(find.text('Copy report'), findsNothing);

    await tester.tap(find.text('Start a comparison'));
    await tester.pumpAndSettle();
    expect(find.text('Compare Signatures'), findsWidgets);
  });

  testWidgets('The summary matches the saved comparisons',
      (WidgetTester tester) async {
    HistoryStore.instance.seedForTest(seedRecords());

    await pumpToDashboard(tester);
    await openReports(tester);

    // Header + summary cards.
    expect(find.text('Based on 3 saved comparisons'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // comparisons saved
    expect(find.text('73%'), findsOneWidget); // average score
    expect(find.text('67%'), findsOneWidget); // match rate

    // Verdict breakdown: counts and rounded shares.
    expect(find.text('Very similar'), findsOneWidget);
    expect(find.text('Similar'), findsOneWidget);
    expect(find.text('Somewhat similar'), findsOneWidget);
    expect(find.text('Different'), findsOneWidget);
    expect(find.text('33%'), findsNWidgets(3));
    expect(find.text('0%'), findsOneWidget);

    // Below the fold: the capture-method breakdown.
    await tester.scrollUntilVisible(find.text('By capture method'), 300);
    expect(find.text('Drawn'), findsOneWidget);
    expect(find.text('2 ×'), findsOneWidget);
    expect(find.text('68% avg'), findsOneWidget);
    expect(find.text('Uploaded'), findsOneWidget);
    expect(find.text('1 ×'), findsOneWidget);
    expect(find.text('82% avg'), findsOneWidget);
  });

  testWidgets('Reports update when a new comparison is saved',
      (WidgetTester tester) async {
    // Two matches today: average 89%, match rate 100%.
    HistoryStore.instance.seedForTest(<ComparisonRecord>[
      makeRecord(
        id: 'SC-6101',
        verdict: ComparisonVerdict.verySimilar,
        similarity: 96,
        when: DateTime(2026, 12, 25, 9, 15),
      ),
      makeRecord(
        id: 'SC-6102',
        verdict: ComparisonVerdict.similar,
        similarity: 82,
        when: DateTime(2026, 12, 25, 8, 0),
      ),
    ]);

    await pumpToDashboard(tester);
    await openReports(tester);

    expect(find.text('Based on 2 saved comparisons'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget); // match rate

    // A third comparison is saved while the tab is open (what the
    // comparison screen does) — every figure moves. The write encodes
    // in an isolate, so it needs a real-async window (see
    // helpers/async_helper.dart).
    await tester.runAsync(
      () => HistoryStore.instance.add(
        makeRecord(
          id: '',
          verdict: ComparisonVerdict.different,
          similarity: 40,
          when: DateTime(2026, 12, 22, 16, 45),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Based on 3 saved comparisons'), findsOneWidget);
    expect(find.text('73%'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('33%'), findsNWidgets(3));
    expect(find.text('100%'), findsNothing);
  });

  testWidgets('The seven-day trend buckets each day\'s average score',
      (WidgetTester tester) async {
    HistoryStore.instance.seedForTest(<ComparisonRecord>[
      makeRecord(
        id: 'SC-6201',
        verdict: ComparisonVerdict.verySimilar,
        similarity: 90,
        when: DateTime(2026, 12, 25, 9, 15),
      ),
      makeRecord(
        id: 'SC-6202',
        verdict: ComparisonVerdict.different,
        similarity: 60,
        when: DateTime(2026, 12, 22, 16, 45),
      ),
    ]);

    await pumpToDashboard(tester);
    await openReports(tester);

    // Today's bucket reads 90%, three days ago 60% — neither collides
    // with the summary cards (average 75%, match rate 50%).
    await tester.scrollUntilVisible(find.text('90%'), 300);
    expect(find.text('90%'), findsOneWidget);
    expect(find.text('60%'), findsOneWidget);
    expect(
      find.textContaining('Days without comparisons stay empty'),
      findsOneWidget,
    );
  });

  testWidgets('Copy report exports the summary to the clipboard',
      (WidgetTester tester) async {
    HistoryStore.instance.seedForTest(seedRecords());

    final List<MethodCall> platformCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        platformCalls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await pumpToDashboard(tester);
    await openReports(tester);

    await tester.scrollUntilVisible(find.text('Copy report'), 300);
    await tester.tap(find.text('Copy report'));
    await tester.pumpAndSettle();

    expect(find.text('Report copied to the clipboard.'), findsOneWidget);

    final MethodCall? setData = platformCalls
        .where((MethodCall call) => call.method == 'Clipboard.setData')
        .firstOrNull;
    expect(setData, isNotNull);
    final String text =
        (setData!.arguments! as Map<Object?, Object?>)['text']! as String;
    expect(text, contains('SignaCheck comparison report'));
    expect(text, contains('Comparisons: 3'));
    expect(text, contains('Average similarity: 73%'));
  });
}
