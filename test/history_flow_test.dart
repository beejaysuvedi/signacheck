import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';
import 'package:signacheck/models/captured_signature.dart';
import 'package:signacheck/models/comparison_record.dart';
import 'package:signacheck/services/history_store.dart';
import 'package:signacheck/services/signature_comparison.dart';
import 'package:signacheck/services/signature_session.dart';

import 'helpers/async_helper.dart';
import 'helpers/compare_helper.dart';
import 'helpers/login_helper.dart';
import 'helpers/test_images.dart';
import 'helpers/test_storage.dart';

/// History tab: the empty state, a real comparison landing in the list,
/// verdict filters, the record detail (open, compare-again, delete),
/// clearing the list and persistence across an app restart.
void main() {
  // Per test: an in-memory store plus fresh settings/history loads, so
  // every storage future belongs to the current test's zone (see
  // helpers/test_storage.dart). The signature session is static state
  // shared by the whole file, so it is reset with it.
  setUp(() {
    primeStorage();
    SignatureSession.reset();
  });

  Future<void> pumpToDashboard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();
    await completeLogin(tester);
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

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

  /// The verdict chips live in the horizontal filter bar; the same labels
  /// also appear on the tiles, so chip taps are scoped to the bar. The bar
  /// scrolls sideways and the later chips start off-screen, so bring the
  /// chip into view before tapping it.
  Finder filterChip(String label) => find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.text(label),
      );

  Future<void> tapFilterChip(WidgetTester tester, String label) async {
    final Finder chip = filterChip(label);
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }

  void fillSession() {
    SignatureSession.reset();
    SignatureSession.drawn = CapturedSignature(
      bytes: buildSignatureCurve(),
      source: SignatureSource.drawn,
      capturedAt: DateTime(2026, 12, 25, 9, 0),
    );
    SignatureSession.uploaded = CapturedSignature(
      bytes: buildSignatureCurve(amplitude: 24, phase: 0.4),
      source: SignatureSource.uploaded,
      capturedAt: DateTime(2026, 12, 25, 9, 1),
    );
  }

  testWidgets('History starts empty and offers the first comparison',
      (WidgetTester tester) async {
    await pumpToDashboard(tester);
    await openTab(tester, 'History');

    expect(find.text('Nothing saved yet'), findsOneWidget);
    expect(find.text('No comparisons yet'), findsOneWidget);
    expect(find.text('1 comparison saved'), findsNothing);
    expect(find.text('Saved on this device only'), findsNothing);

    await tester.tap(find.text('Start a comparison'));
    await tester.pumpAndSettle();

    expect(find.text('Compare Signatures'), findsWidgets);
    expect(find.text('Signature A'), findsOneWidget);
  });

  testWidgets('A finished comparison shows up in history and opens its detail',
      (WidgetTester tester) async {
    fillSession();
    await pumpToDashboard(tester);

    await tester.tap(find.text('Start Comparison'));
    await tester.pumpAndSettle();
    await compareAndWaitForResults(tester);
    expect(find.text('Comparison Results'), findsOneWidget);

    // The record is written before the results screen is pushed, so the
    // store already describes exactly what the results showed.
    final ComparisonRecord saved = HistoryStore.instance.records.single;
    expect(saved.id, 'SC-1001');

    await tester.scrollUntilVisible(find.text('Back to home'), 300);
    await tester.tap(find.text('Back to home'));
    await tester.pumpAndSettle();

    await openTab(tester, 'History');
    expect(find.text('1 comparison saved'), findsOneWidget);
    expect(find.text('Comparison SC-1001'), findsOneWidget);
    expect(find.text('${saved.similarityPercent}%'), findsOneWidget);

    // The detail route covers the list, so only the detail's own
    // 'Comparison SC-1001' (the app bar) is onstage.
    await tester.tap(find.text('Comparison SC-1001'));
    await tester.pumpAndSettle();
    expect(find.text('Comparison SC-1001'), findsOneWidget);
    expect(find.text('Visual similarity'), findsOneWidget);
    expect(find.text('${saved.similarityPercent}%'), findsOneWidget);
    expect(find.text('Similarity is not proof'), findsOneWidget);

    expect(find.text('Similarity is not proof'), findsOneWidget);

    // The detail body is a ListView, which unmounts whatever is scrolled
    // far out of view — so each section is asserted while it is on screen
    // rather than after jumping to the bottom of the page.
    await tester.scrollUntilVisible(find.text('Difference metrics'), 300);
    expect(find.text('Difference metrics'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('What this means'), 300);
    expect(find.text('What this means'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Delete this record'), 300);
    expect(find.text('Compare again'), findsOneWidget);
    expect(find.text('Back to history'), findsOneWidget);
    expect(find.text(saved.method), findsOneWidget);
  });

  testWidgets('Verdict filters narrow the list', (WidgetTester tester) async {
    HistoryStore.instance.seedForTest(<ComparisonRecord>[
      makeRecord(
        id: 'SC-2001',
        verdict: ComparisonVerdict.verySimilar,
        similarity: 96,
      ),
      makeRecord(id: 'SC-2002', verdict: ComparisonVerdict.similar, similarity: 82),
      makeRecord(id: 'SC-2003', verdict: ComparisonVerdict.different, similarity: 40),
    ]);

    await pumpToDashboard(tester);
    await openTab(tester, 'History');

    expect(find.text('3 comparisons saved'), findsOneWidget);
    expect(find.text('Comparison SC-2001'), findsOneWidget);
    expect(find.text('Comparison SC-2002'), findsOneWidget);
    expect(find.text('Comparison SC-2003'), findsOneWidget);

    // Only the "Different" record survives the filter.
    await tapFilterChip(tester, 'Different');
    expect(find.text('Comparison SC-2003'), findsOneWidget);
    expect(find.text('Comparison SC-2001'), findsNothing);
    expect(find.text('Comparison SC-2002'), findsNothing);

    // A verdict no record has shows the filtered empty state.
    await tapFilterChip(tester, 'Somewhat similar');
    expect(find.text('No comparisons with this verdict yet.'), findsOneWidget);
    expect(find.text('Comparison SC-2003'), findsNothing);

    // Tapping the selected chip again clears the filter.
    await tapFilterChip(tester, 'Somewhat similar');
    expect(find.text('Comparison SC-2001'), findsOneWidget);
    expect(find.text('Comparison SC-2002'), findsOneWidget);
    expect(find.text('Comparison SC-2003'), findsOneWidget);
  });

  testWidgets('The record detail deletes a comparison', (WidgetTester tester) async {
    HistoryStore.instance.seedForTest(<ComparisonRecord>[
      makeRecord(
        id: 'SC-3001',
        verdict: ComparisonVerdict.different,
        similarity: 30,
      ),
    ]);

    await pumpToDashboard(tester);
    await openTab(tester, 'History');
    await tester.tap(find.text('Comparison SC-3001'));
    await tester.pumpAndSettle();
    expect(find.text('Comparison SC-3001'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Delete this record'), 300);
    await tester.tap(find.text('Delete this record'));
    await tester.pumpAndSettle();

    expect(find.text('Delete this comparison?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Delete'),
      ),
    );
    // The store persists through an isolate, so wait for the list to
    // rebuild instead of pumping blindly (see helpers/async_helper.dart).
    await pumpUntil(
      tester,
      () => find.text('No comparisons yet').evaluate().isNotEmpty,
      reason: 'the empty history list after deleting the record',
    );

    // Back on the (now empty) list, and the store agrees.
    expect(find.text('No comparisons yet'), findsOneWidget);
    expect(find.text('Nothing saved yet'), findsOneWidget);
    expect(HistoryStore.instance.isEmpty, isTrue);

    // The deletion was persisted, not just dropped from memory. The
    // reload decodes in an isolate, which needs a real-async window.
    HistoryStore.instance.resetForTest();
    await tester.runAsync(() => HistoryStore.instance.ensureLoaded());
    expect(HistoryStore.instance.isEmpty, isTrue);
  });

  testWidgets('Compare again from the detail reopens the comparison screen',
      (WidgetTester tester) async {
    HistoryStore.instance.seedForTest(<ComparisonRecord>[
      makeRecord(
        id: 'SC-4001',
        verdict: ComparisonVerdict.similar,
        similarity: 84,
      ),
    ]);

    await pumpToDashboard(tester);
    await openTab(tester, 'History');
    await tester.tap(find.text('Comparison SC-4001'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Compare again'), 300);
    await tester.tap(find.text('Compare again'));
    await tester.pumpAndSettle();

    // Back at the shell's comparison screen, not the results.
    expect(find.text('Compare Signatures'), findsWidgets);
    expect(find.text('Signature A'), findsOneWidget);
    expect(find.text('Signature B'), findsOneWidget);
    expect(find.text('Comparison SC-4001'), findsNothing);
  });

  testWidgets('History persists across an app restart',
      (WidgetTester tester) async {
    await pumpToDashboard(tester);
    await openTab(tester, 'History');
    expect(find.text('No comparisons yet'), findsOneWidget);

    // A record saved while the app runs shows up immediately (this is
    // what the comparison screen does after a compare). The write
    // encodes in an isolate, so it needs a real-async window (see
    // helpers/async_helper.dart).
    final ComparisonRecord stored = (await tester.runAsync(
      () => HistoryStore.instance.add(
        makeRecord(
          id: '',
          verdict: ComparisonVerdict.similar,
          similarity: 84,
        ),
      ),
    ))!;
    await tester.pump();
    expect(stored.id, 'SC-1001');
    expect(find.text('Comparison SC-1001'), findsOneWidget);
    expect(find.text('1 comparison saved'), findsOneWidget);

    // Restart: tear the app down, reload the store from disk, boot again.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    HistoryStore.instance.resetForTest();
    // The reload decodes in an isolate too — same real-async window.
    await tester.runAsync(() => HistoryStore.instance.ensureLoaded());
    expect(HistoryStore.instance.records.single.id, 'SC-1001');

    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();
    await completeLogin(tester);
    await openTab(tester, 'History');

    expect(find.text('1 comparison saved'), findsOneWidget);
    expect(find.text('Comparison SC-1001'), findsOneWidget);
    expect(find.text('84%'), findsOneWidget);
  });

  testWidgets('Clear history empties the list after confirmation',
      (WidgetTester tester) async {
    HistoryStore.instance.seedForTest(<ComparisonRecord>[
      makeRecord(
        id: 'SC-5001',
        verdict: ComparisonVerdict.verySimilar,
        similarity: 97,
      ),
      makeRecord(
        id: 'SC-5002',
        verdict: ComparisonVerdict.different,
        similarity: 25,
      ),
    ]);

    await pumpToDashboard(tester);
    await openTab(tester, 'History');
    expect(find.text('2 comparisons saved'), findsOneWidget);

    // Cancelling leaves everything alone.
    await tester.tap(find.widgetWithText(TextButton, 'Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Clear history?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Cancel'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 comparisons saved'), findsOneWidget);
    expect(HistoryStore.instance.count, 2);

    // Confirming wipes the list and the store. The store persists
    // through an isolate, so wait for the empty state instead of
    // pumping blindly (see helpers/async_helper.dart).
    await tester.tap(find.widgetWithText(TextButton, 'Clear'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Clear'),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text('No comparisons yet').evaluate().isNotEmpty,
      reason: 'the empty history list after clearing',
    );

    expect(find.text('No comparisons yet'), findsOneWidget);
    expect(find.text('Nothing saved yet'), findsOneWidget);
    expect(HistoryStore.instance.isEmpty, isTrue);
  });
}
