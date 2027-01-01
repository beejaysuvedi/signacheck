import 'package:flutter_test/flutter_test.dart';

/// Pumps the widget tree in short real-async windows until [condition]
/// holds, then settles the frame.
///
/// The signature pipelines and [HistoryStore] do their heavy work in real
/// isolates, and those futures only resolve while the test is inside
/// [WidgetTester.runAsync] — the test's own fake-async zone never receives
/// the isolate replies (the same lesson recorded in
/// `helpers/compare_helper.dart`). A single fixed delay would be a guess,
/// and a plain `pumpAndSettle` spins on the loading spinner until it
/// times out, so poll instead: each iteration gives the isolate a real
/// window to finish, then advances the fake clock so the resulting frame
/// can draw.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String reason,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out after ${timeout.inSeconds}s waiting for $reason');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  // Let any route transition or snackbar triggered along the way finish.
  await tester.pumpAndSettle();
}
