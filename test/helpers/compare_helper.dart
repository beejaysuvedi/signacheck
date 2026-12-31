import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Taps **Compare Signatures** and waits until the results screen renders.
///
/// The comparison itself and the history-record encoding both run in real
/// isolates, and their futures only resolve while the test is inside
/// [WidgetTester.runAsync] (the test's own async zone never receives the
/// isolate replies). A single fixed delay is a guess — spawn time on a cold
/// engine plus the image work can exceed it under load — and a plain
/// `pumpAndSettle` would spin on the comparing spinner until it times out.
/// So poll in short real-async windows until the results appear.
Future<void> compareAndWaitForResults(
  WidgetTester tester, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Compare Signatures'));

  final DateTime deadline = DateTime.now().add(timeout);
  while (find.text('Comparison Results').evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      fail(
        'Comparison did not finish within $timeout '
        '(the compare flow never reached the results screen)',
      );
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    // Advance the fake clock as well so the pushed route's transition
    // animation can tick.
    await tester.pump(const Duration(milliseconds: 100));
  }

  // Let the results screen finish its entry transition.
  await tester.pumpAndSettle();
}
