import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';
import 'package:signacheck/models/captured_signature.dart';
import 'package:signacheck/services/signature_session.dart';
import 'package:signacheck/utils/app_assets.dart';

import 'helpers/async_helper.dart';
import 'helpers/fake_camera_platform.dart';
import 'helpers/login_helper.dart';
import 'helpers/test_images.dart';
import 'helpers/test_storage.dart';

// Progress lines are the point of the evidence test: they report where
// each file came from while it runs.
// ignore_for_file: avoid_print

/// Input-method matrix for the comparison screen: Signature A and
/// Signature B must each support draw, gallery upload and camera scan,
/// chosen independently — saving into one slot may never touch the
/// other, and both slots must offer exactly the same buttons.
///
/// Also writes two evidence pictures of the updated screen to
/// `$COMPARE_EVIDENCE_DIR` (default `test/evidence`).
void main() {
  setUp(primeStorage);
  const Size phone = Size(390, 844);

  Future<void> pumpToDashboard(WidgetTester tester) async {
    tester.view.physicalSize = phone * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();
    await completeLogin(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -220));
    await tester.pumpAndSettle();
  }

  /// Lets real async work (isolates, image codecs) finish; plain
  /// `pumpAndSettle` cannot wait for it.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
  }

  FakeCameraPlatform installFake() {
    final FakeCameraPlatform fake = FakeCameraPlatform(
      takePictureBytes: buildStrokePhoto(),
    );
    CameraPlatform.instance = fake;
    return fake;
  }

  CapturedSignature capture(Uint8List bytes, SignatureSource source) =>
      CapturedSignature(
        bytes: bytes,
        source: source,
        capturedAt: DateTime.now(),
      );

  /// Seeds the standalone session (the way the dashboard flow does) with
  /// two captures of different sources, so the comparison screen opens
  /// with both slots filled.
  void seedSession(SignatureSource sourceA, SignatureSource sourceB) {
    SignatureSession.reset();
    void store(SignatureSource source, Uint8List bytes) {
      final CapturedSignature captured = capture(bytes, source);
      switch (source) {
        case SignatureSource.drawn:
          SignatureSession.drawn = captured;
        case SignatureSource.uploaded:
          SignatureSession.uploaded = captured;
        case SignatureSource.scanned:
          SignatureSession.scanned = captured;
      }
    }

    store(sourceA, buildSignatureCurve());
    store(sourceB, buildSignatureCurve(amplitude: 24, phase: 0.4));
  }

  Future<void> openComparison(WidgetTester tester) async {
    await tester.tap(find.text('Start Comparison'));
    await tester.pumpAndSettle();
    // Let the slot previews decode their images.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 350)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  Future<void> openReplaceSheet(WidgetTester tester, {required bool forB}) async {
    final Finder replaceButtons = find.widgetWithText(OutlinedButton, 'Replace');
    expect(replaceButtons, findsNWidgets(2), reason: 'both slots are filled');
    await tester.tap(forB ? replaceButtons.last : replaceButtons.first);
    await tester.pumpAndSettle();
  }

  Future<void> dismissSheet(WidgetTester tester) async {
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
  }

  /// Draws one stroke on the draw screen, saves it and pops back.
  Future<void> drawAndSave(WidgetTester tester) async {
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
    // Saving keeps the preview open — return to the comparison screen.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
  }

  /// Loads the bundled demo image on the upload screen and uses it.
  Future<void> uploadDemoAndUse(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(OutlinedButton, 'Use demo signature'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Use this signature'));
    // "Use this signature" runs the photo pipeline in a real isolate and
    // swaps the button label for a spinner while it works, so wait for
    // the route itself to go (the AppBar title disappears with it)
    // instead of pumping blindly (see helpers/async_helper.dart).
    await pumpUntil(
      tester,
      () => find.text('Upload Signature').evaluate().isEmpty,
      reason: 'the upload screen to close after "Use this signature"',
    );
  }

  /// Drives the scan screen: shutter → check crop → accept → use.
  Future<void> scanAndUse(WidgetTester tester) async {
    await tester.tap(find.text('Scan with camera'));
    await tester.pumpAndSettle();
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('camera-shutter')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('accept-crop')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('use-scanned-signature')));
    await settle(tester);
  }

  bool compareEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Compare Signatures'),
          )
          .onPressed !=
      null;

  /// Captures the whole screen (including the open sheet) as a PNG.
  Future<void> screenshot(WidgetTester tester, String path) async {
    final RenderRepaintBoundary boundary = tester
        .renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey<String>('evidence-root')),
    );
    // `toImage` finishes when the frame is drawn: start it, pump the
    // frame, then await — waiting inside `runAsync` never draws and
    // hangs (the lesson from the camera evidence test).
    final Future<ui.Image> pending = boundary.toImage(pixelRatio: 3);
    await tester.pump();
    final ui.Image image = await pending;
    final ByteData? png = await tester.runAsync<ByteData>(() async {
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      return data!;
    });
    File(path).writeAsBytesSync(png!.buffer.asUint8List());
    image.dispose();
    print('evidence: wrote $path');
  }

  // -------------------------------------------------------------------------

  testWidgets('Both slots offer exactly the same three input methods',
      (WidgetTester tester) async {
    seedSession(SignatureSource.drawn, SignatureSource.uploaded);
    await pumpToDashboard(tester);
    await openComparison(tester);

    // Identical action buttons on both cards.
    expect(find.widgetWithText(OutlinedButton, 'Replace'), findsNWidgets(2));

    // Slot A: draw, upload, scan — plus remove.
    await openReplaceSheet(tester, forB: false);
    expect(find.text('Replace signature A'), findsOneWidget);
    expect(find.text('Draw signature'), findsOneWidget);
    expect(find.text('Upload signature'), findsOneWidget);
    expect(find.text('Scan with camera'), findsOneWidget);
    expect(find.text('Remove signature'), findsOneWidget);
    await dismissSheet(tester);

    // Slot B: the very same options.
    await openReplaceSheet(tester, forB: true);
    expect(find.text('Replace signature B'), findsOneWidget);
    expect(find.text('Draw signature'), findsOneWidget);
    expect(find.text('Upload signature'), findsOneWidget);
    expect(find.text('Scan with camera'), findsOneWidget);
    expect(find.text('Remove signature'), findsOneWidget);
    await dismissSheet(tester);

    SignatureSession.reset();
  });

  // -------------------------------------------------------------------------
  // Signature A
  // -------------------------------------------------------------------------

  testWidgets('Signature A: draw replaces A only', (WidgetTester tester) async {
    seedSession(SignatureSource.uploaded, SignatureSource.scanned);
    await pumpToDashboard(tester);
    await openComparison(tester);
    final CapturedSignature originalB = SignatureSession.slotB!;
    final CapturedSignature originalScanned = SignatureSession.scanned!;

    await openReplaceSheet(tester, forB: false);
    await tester.tap(find.text('Draw signature'));
    await tester.pumpAndSettle();
    await drawAndSave(tester);

    expect(SignatureSession.slotA!.source, SignatureSource.drawn);
    expect(SignatureSession.slotA!.bytes, isNotEmpty);
    expect(find.text('Drawn'), findsOneWidget);
    expect(find.text('Scanned'), findsOneWidget);
    // B — and every other session field — is untouched.
    expect(SignatureSession.slotB, same(originalB));
    expect(SignatureSession.scanned, same(originalScanned));
    expect(compareEnabled(tester), isTrue);

    SignatureSession.reset();
  });

  testWidgets('Signature A: gallery upload replaces A only',
      (WidgetTester tester) async {
    seedSession(SignatureSource.drawn, SignatureSource.uploaded);
    await pumpToDashboard(tester);
    await openComparison(tester);
    final CapturedSignature originalB = SignatureSession.slotB!;
    final CapturedSignature originalUploaded = SignatureSession.uploaded!;
    final ByteData demo = await rootBundle.load(AppAssets.sampleSignature);
    final Uint8List rawDemo = demo.buffer.asUint8List(
      demo.offsetInBytes,
      demo.lengthInBytes,
    );

    // B already holds an uploaded signature — A may take the same
    // method without clobbering it.
    await openReplaceSheet(tester, forB: false);
    await tester.tap(find.text('Upload signature'));
    await tester.pumpAndSettle();
    await uploadDemoAndUse(tester);

    expect(SignatureSession.slotA!.source, SignatureSource.uploaded);
    expect(find.text('Uploaded'), findsNWidgets(2));
    // A got the demo image (through the shared photo pipeline, so not
    // the raw file bytes) while B kept its own capture.
    expect(SignatureSession.slotA!.bytes, isNot(equals(rawDemo)));
    expect(SignatureSession.slotB, same(originalB));
    expect(SignatureSession.uploaded, same(originalUploaded));
    expect(SignatureSession.slotA!.bytes, isNot(equals(originalB.bytes)));
    expect(compareEnabled(tester), isTrue);

    SignatureSession.reset();
  });

  testWidgets('Signature A: camera scan replaces A only',
      (WidgetTester tester) async {
    installFake();
    seedSession(SignatureSource.drawn, SignatureSource.uploaded);
    await pumpToDashboard(tester);
    await openComparison(tester);
    final CapturedSignature originalB = SignatureSession.slotB!;
    final CapturedSignature originalUploaded = SignatureSession.uploaded!;

    await openReplaceSheet(tester, forB: false);
    await tester.tap(find.text('Scan with camera'));
    await tester.pumpAndSettle();
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('camera-shutter')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('accept-crop')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('use-scanned-signature')));
    await settle(tester);

    expect(SignatureSession.slotA!.source, SignatureSource.scanned);
    expect(find.text('Scanned'), findsOneWidget);
    expect(find.text('Uploaded'), findsOneWidget);
    expect(SignatureSession.slotB, same(originalB));
    expect(SignatureSession.uploaded, same(originalUploaded));
    expect(compareEnabled(tester), isTrue);

    SignatureSession.reset();
  });

  // -------------------------------------------------------------------------
  // Signature B
  // -------------------------------------------------------------------------

  testWidgets('Signature B: draw replaces B only', (WidgetTester tester) async {
    seedSession(SignatureSource.drawn, SignatureSource.uploaded);
    await pumpToDashboard(tester);
    await openComparison(tester);
    final CapturedSignature originalA = SignatureSession.slotA!;

    await openReplaceSheet(tester, forB: true);
    await tester.tap(find.text('Draw signature'));
    await tester.pumpAndSettle();
    await drawAndSave(tester);

    expect(SignatureSession.slotB!.source, SignatureSource.drawn);
    expect(SignatureSession.slotB!.bytes, isNotEmpty);
    expect(SignatureSession.slotA, same(originalA));
    // A: Drawn, B: Drawn — the same method on both sides is allowed
    // and stays comparable (two different images).
    expect(find.text('Drawn'), findsNWidgets(2));
    expect(SignatureSession.slotA!.bytes, isNot(equals(SignatureSession.slotB!.bytes)));
    expect(compareEnabled(tester), isTrue);

    SignatureSession.reset();
  });

  testWidgets('Signature B: gallery upload replaces B only',
      (WidgetTester tester) async {
    seedSession(SignatureSource.drawn, SignatureSource.scanned);
    await pumpToDashboard(tester);
    await openComparison(tester);
    final CapturedSignature originalA = SignatureSession.slotA!;
    final CapturedSignature originalDrawn = SignatureSession.drawn!;

    await openReplaceSheet(tester, forB: true);
    await tester.tap(find.text('Upload signature'));
    await tester.pumpAndSettle();
    await uploadDemoAndUse(tester);

    expect(SignatureSession.slotB!.source, SignatureSource.uploaded);
    expect(find.text('Drawn'), findsOneWidget);
    expect(find.text('Uploaded'), findsOneWidget);
    expect(SignatureSession.slotA, same(originalA));
    expect(SignatureSession.drawn, same(originalDrawn));
    expect(compareEnabled(tester), isTrue);

    SignatureSession.reset();
  });

  testWidgets('Signature B: camera scan replaces B only',
      (WidgetTester tester) async {
    installFake();
    seedSession(SignatureSource.drawn, SignatureSource.uploaded);
    await pumpToDashboard(tester);
    await openComparison(tester);
    final CapturedSignature originalA = SignatureSession.slotA!;
    final CapturedSignature originalDrawn = SignatureSession.drawn!;

    await openReplaceSheet(tester, forB: true);
    await scanAndUse(tester);

    expect(SignatureSession.slotB!.source, SignatureSource.scanned);
    expect(find.text('Scanned'), findsOneWidget);
    expect(find.text('Drawn'), findsOneWidget);
    expect(SignatureSession.slotA, same(originalA));
    expect(SignatureSession.drawn, same(originalDrawn));
    expect(compareEnabled(tester), isTrue);

    SignatureSession.reset();
  });

  // -------------------------------------------------------------------------
  // Evidence
  // -------------------------------------------------------------------------

  testWidgets('Evidence: comparison screen and the replace sheet',
      (WidgetTester tester) async {
    const String dir = String.fromEnvironment(
      'COMPARE_EVIDENCE_DIR',
      defaultValue: 'test/evidence',
    );
    Directory(dir).createSync(recursive: true);

    seedSession(SignatureSource.drawn, SignatureSource.uploaded);
    tester.view.physicalSize = phone * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const RepaintBoundary(
        key: ValueKey<String>('evidence-root'),
        child: SignaCheckApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();
    await completeLogin(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -220));
    await tester.pumpAndSettle();
    await openComparison(tester);

    await screenshot(tester, '$dir/4_comparison_screen.png');

    await openReplaceSheet(tester, forB: false);
    await screenshot(tester, '$dir/5_comparison_replace_sheet.png');
    await dismissSheet(tester);

    // The same sheet for slot B — identical options, other slot.
    await openReplaceSheet(tester, forB: true);
    await screenshot(tester, '$dir/6_comparison_replace_sheet_b.png');

    SignatureSession.reset();
  });
}
