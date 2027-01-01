import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';
import 'package:signacheck/models/captured_signature.dart';
import 'package:signacheck/services/signature_session.dart';

import 'helpers/compare_helper.dart';
import 'helpers/login_helper.dart';
import 'helpers/test_images.dart';
import 'helpers/test_storage.dart';

/// Phase 5 flow tests: comparison screen, replace sheet and results.
void main() {
  setUp(primeStorage);

  Future<void> pumpToDashboard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();
    await completeLogin(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -220));
    await tester.pumpAndSettle();
  }

  /// Drags the results list down until [finder] has been built, so tests
  /// don't depend on exact pixel offsets as sections grow.
  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    final Finder list = find.byType(ListView).first;
    for (int i = 0; i < 30 && finder.evaluate().isEmpty; i++) {
      await tester.drag(list, const Offset(0, -60));
      await tester.pumpAndSettle();
    }
    // Built is not the same as on screen: the cache extent keeps off-screen
    // children alive, so settle the target in the viewport before tapping it.
    if (finder.evaluate().isNotEmpty) {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
    }
  }

  CapturedSignature capture(Uint8List bytes, SignatureSource source) =>
      CapturedSignature(
        bytes: bytes,
        source: source,
        capturedAt: DateTime.now(),
      );

  void fillSession() {
    SignatureSession.reset();
    SignatureSession.drawn = capture(buildSignatureCurve(), SignatureSource.drawn);
    SignatureSession.uploaded = capture(
      buildSignatureCurve(amplitude: 24, phase: 0.4),
      SignatureSource.uploaded,
    );
  }

  testWidgets('Empty session: validation banner and disabled compare',
      (WidgetTester tester) async {
    SignatureSession.reset();
    await pumpToDashboard(tester);

    await tester.tap(find.text('Start Comparison'));
    await tester.pumpAndSettle();

    expect(find.text('Compare Signatures'), findsWidgets);
    expect(find.text('Signature A'), findsOneWidget);
    expect(find.text('Signature B'), findsOneWidget);
    expect(find.text('Empty'), findsNWidgets(2));
    expect(find.text('Two signatures needed'), findsOneWidget);

    final FilledButton compareButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Compare Signatures'),
    );
    expect(compareButton.onPressed, isNull);

    // The Add action opens the replace sheet with every method available.
    await tester.tap(find.widgetWithText(OutlinedButton, 'Add').first);
    await tester.pumpAndSettle();
    expect(find.text('Replace signature A'), findsOneWidget);
    expect(find.text('Draw signature'), findsOneWidget);
    expect(find.text('Upload signature'), findsOneWidget);
    expect(find.text('Scan with camera'), findsOneWidget);
    expect(find.text('Remove signature'), findsNothing);

    // Dismissing the sheet leaves the slots untouched.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Empty'), findsNWidgets(2));
  });

  testWidgets('Compare flow: slots from session, results, compare again',
      (WidgetTester tester) async {
    fillSession();
    await pumpToDashboard(tester);

    await tester.tap(find.text('Start Comparison'));
    await tester.pumpAndSettle();

    // Both slots are seeded from the session.
    expect(find.text('Drawn'), findsOneWidget);
    expect(find.text('Uploaded'), findsOneWidget);
    expect(find.text('Two signatures needed'), findsNothing);

    final FilledButton compareButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Compare Signatures'),
    );
    expect(compareButton.onPressed, isNotNull);

    // The comparison and the history preview encoding both run in real
    // isolates — wait for the results instead of guessing a delay.
    await compareAndWaitForResults(tester);

    expect(find.text('Comparison Results'), findsOneWidget);
    expect(find.text('Visual similarity'), findsOneWidget);
    expect(find.textContaining('%'), findsWidgets);
    expect(find.text('Where they differ'), findsOneWidget);
    // The non-authenticity disclaimer is always present.
    expect(find.text('Similarity is not proof'), findsOneWidget);

    // The tab row, note and legend push the metrics below the fold.
    await scrollTo(tester, find.text('Position difference'));
    expect(find.text('Difference metrics'), findsOneWidget);
    expect(find.text('Shape difference'), findsOneWidget);
    expect(find.text('Size difference'), findsOneWidget);
    expect(find.text('Position difference'), findsOneWidget);

    // The originals, explanation and actions sit below the fold.
    await scrollTo(tester, find.text('B · Uploaded'));
    expect(find.text('A · Drawn'), findsOneWidget);
    expect(find.text('B · Uploaded'), findsOneWidget);

    await scrollTo(tester, find.text('What this means'));
    expect(find.text('What this means'), findsOneWidget);

    // Compare again pops back to the comparison screen with both slots.
    await scrollTo(tester, find.widgetWithText(FilledButton, 'Compare again'));
    await tester.tap(find.widgetWithText(FilledButton, 'Compare again'));
    await tester.pumpAndSettle();
    expect(find.text('Comparison Results'), findsNothing);
    expect(find.text('Signature A'), findsOneWidget);
    expect(find.text('Signature B'), findsOneWidget);
    expect(find.text('Drawn'), findsOneWidget);
    expect(find.text('Uploaded'), findsOneWidget);
  });

  testWidgets('Difference section: map note, legend and original tabs',
      (WidgetTester tester) async {
    fillSession();
    await pumpToDashboard(tester);

    await tester.tap(find.text('Start Comparison'));
    await tester.pumpAndSettle();
    await compareAndWaitForResults(tester);

    // Bring the difference card into view; the map is the default view with
    // its disclaimer and legend.
    await scrollTo(tester, find.text('Comparison map'));
    expect(find.text('Comparison map'), findsOneWidget);
    expect(find.textContaining('generated comparison map'), findsOneWidget);
    expect(find.text('Only in signature A'), findsOneWidget);
    expect(find.text('Only in signature B'), findsOneWidget);
    expect(find.text('In both signatures'), findsOneWidget);
    expect(find.text('Signature A · Drawn'), findsNothing);

    // Switching to an original shows that signature's caption and drops the
    // map-only note and legend.
    await tester.tap(find.text('Signature A'));
    await tester.pumpAndSettle();
    expect(find.text('Signature A · Drawn'), findsOneWidget);
    expect(find.textContaining('generated comparison map'), findsNothing);
    expect(find.text('Only in signature A'), findsNothing);

    await tester.tap(find.text('Signature B'));
    await tester.pumpAndSettle();
    expect(find.text('Signature B · Uploaded'), findsOneWidget);
    expect(find.text('Signature A · Drawn'), findsNothing);

    // Back to the map restores the note and legend.
    await tester.tap(find.text('Comparison map'));
    await tester.pumpAndSettle();
    expect(find.textContaining('generated comparison map'), findsOneWidget);
    expect(find.text('Only in signature A'), findsOneWidget);
    expect(find.text('Signature B · Uploaded'), findsNothing);
  });

  testWidgets('Replace sheet offers all three input methods for both slots',
      (WidgetTester tester) async {
    fillSession();
    await pumpToDashboard(tester);

    await tester.tap(find.text('Start Comparison'));
    await tester.pumpAndSettle();

    // Slot A (Drawn): every method is offered, whatever slot B holds —
    // each save lands in its own slot, so the same source may be picked
    // on both sides.
    await tester.tap(find.widgetWithText(OutlinedButton, 'Replace').first);
    await tester.pumpAndSettle();
    expect(find.text('Replace signature A'), findsOneWidget);
    expect(find.text('Draw signature'), findsOneWidget);
    expect(find.text('Upload signature'), findsOneWidget);
    expect(find.text('Scan with camera'), findsOneWidget);
    expect(find.text('Remove signature'), findsOneWidget);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Slot B (Uploaded): exactly the same three methods.
    await tester.tap(find.widgetWithText(OutlinedButton, 'Replace').last);
    await tester.pumpAndSettle();
    expect(find.text('Replace signature B'), findsOneWidget);
    expect(find.text('Draw signature'), findsOneWidget);
    expect(find.text('Upload signature'), findsOneWidget);
    expect(find.text('Scan with camera'), findsOneWidget);
    expect(find.text('Remove signature'), findsOneWidget);
  });

  testWidgets('Remove clears the slot, the banner returns and compare '
      'disables', (WidgetTester tester) async {
    fillSession();
    await pumpToDashboard(tester);

    await tester.tap(find.text('Start Comparison'));
    await tester.pumpAndSettle();
    expect(find.text('Drawn'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Replace').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InkWell, 'Remove signature'));
    await tester.pumpAndSettle();

    expect(SignatureSession.drawn, isNull);
    expect(find.text('Empty'), findsOneWidget);
    expect(find.text('Two signatures needed'), findsOneWidget);
    final FilledButton compareButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Compare Signatures'),
    );
    expect(compareButton.onPressed, isNull);
  });
}
