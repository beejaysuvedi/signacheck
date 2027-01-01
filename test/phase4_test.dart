import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';
import 'package:signacheck/models/captured_signature.dart';
import 'package:signacheck/services/signature_session.dart';

import 'helpers/async_helper.dart';
import 'helpers/login_helper.dart';
import 'helpers/test_storage.dart';

/// Phase 4 flow tests: draw + upload screens.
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
    // The feature tiles sit below the fold on a 390x844 screen.
    await tester.drag(find.byType(ListView).first, const Offset(0, -220));
    await tester.pumpAndSettle();
  }

  FilledButton saveButton(WidgetTester tester) => tester
      .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save Signature'));

  OutlinedButton buttonWithLabel(WidgetTester tester, String label) =>
      tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, label));

  testWidgets('Draw signature: undo, clear and save lifecycle',
      (WidgetTester tester) async {
    SignatureSession.reset();
    await pumpToDashboard(tester);

    // Open the draw screen from the dashboard tile.
    await tester.tap(find.text('Draw Signature'));
    await tester.pumpAndSettle();
    expect(find.text('Save Signature'), findsOneWidget);
    expect(find.text('Sign here'), findsOneWidget);

    // Empty canvas: every action is blocked.
    expect(saveButton(tester).onPressed, isNull);
    expect(buttonWithLabel(tester, 'Undo').onPressed, isNull);
    expect(buttonWithLabel(tester, 'Clear').onPressed, isNull);

    // Draw one stroke.
    await tester.drag(
      find.byKey(const ValueKey<String>('signature-canvas')),
      const Offset(60, 40),
    );
    await tester.pump();
    expect(saveButton(tester).onPressed, isNotNull);
    expect(buttonWithLabel(tester, 'Undo').onPressed, isNotNull);
    expect(buttonWithLabel(tester, 'Clear').onPressed, isNotNull);

    // Undo returns to the empty state.
    await tester.tap(find.widgetWithText(OutlinedButton, 'Undo'));
    await tester.pump();
    expect(saveButton(tester).onPressed, isNull);

    // Draw again, then save — capture needs real async (toImage).
    await tester.drag(
      find.byKey(const ValueKey<String>('signature-canvas')),
      const Offset(70, -30),
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save Signature'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Captured signature'), findsOneWidget);
    expect(SignatureSession.drawn, isNotNull);
    expect(SignatureSession.drawn!.source, SignatureSource.drawn);
    expect(SignatureSession.drawn!.bytes, isNotEmpty);

    // Clear resets the canvas, the preview and the session.
    await tester.tap(find.widgetWithText(OutlinedButton, 'Clear'));
    await tester.pump();
    expect(find.text('Captured signature'), findsNothing);
    expect(find.text('Sign here'), findsOneWidget);
    expect(SignatureSession.drawn, isNull);
  });

  testWidgets('Upload signature: demo selection, use and remove',
      (WidgetTester tester) async {
    SignatureSession.reset();
    await pumpToDashboard(tester);

    await tester.tap(find.text('Upload Signature'));
    await tester.pumpAndSettle();
    expect(find.text('No image selected'), findsOneWidget);
    expect(SignatureSession.uploaded, isNull);

    // Load the bundled demo image (real async asset read).
    await tester.tap(find.widgetWithText(OutlinedButton, 'Use demo signature'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Preview'), findsOneWidget);
    expect(find.text('Demo image'), findsOneWidget);
    expect(find.text('Ready'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Use this signature'),
      findsOneWidget,
    );

    // "Use" stores the capture and returns to the dashboard. The photo
    // pipeline runs in a real isolate and swaps the button label for a
    // spinner while it works, so wait for the upload screen's own
    // content to leave ("Preview" lives only there) instead of pumping
    // blindly (see helpers/async_helper.dart).
    await tester.tap(
      find.widgetWithText(FilledButton, 'Use this signature'),
    );
    await pumpUntil(
      tester,
      () => find.text('Preview').evaluate().isEmpty,
      reason: 'the upload screen to close after "Use this signature"',
    );
    expect(SignatureSession.uploaded, isNotNull);
    expect(SignatureSession.uploaded!.source, SignatureSource.uploaded);
    expect(find.text('Smart Signature Comparison'), findsOneWidget);

    // Select again, then remove: preview and session are cleared.
    await tester.tap(find.text('Upload Signature'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Use demo signature'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Preview'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Remove'));
    await tester.pump();
    expect(find.text('No image selected'), findsOneWidget);
    expect(SignatureSession.uploaded, isNull);
  });
}
