import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';
import 'package:signacheck/models/captured_signature.dart';
import 'package:signacheck/services/signature_session.dart';
import 'package:signacheck/utils/app_assets.dart';
import 'package:signacheck/utils/formatters.dart';

import 'helpers/compare_helper.dart';
import 'helpers/fake_camera_platform.dart';
import 'helpers/login_helper.dart';
import 'helpers/test_images.dart';
import 'helpers/test_storage.dart';

/// Golden tests double as visual checks: run
/// `flutter test --update-goldens` to render the screens to PNG and inspect
/// them for spacing/alignment problems.
void main() {
  // Per test: an in-memory store plus fresh settings/history loads, so
  // every storage future belongs to the current test's zone (see
  // helpers/test_storage.dart).
  setUp(primeStorage);

  // The dashboard greeting ("Good morning/afternoon/evening") is derived
  // from the wall clock, so the golden only matches during the time of
  // day it was recorded in. Pin the clock to the morning the
  // `goldens/dashboard.png` was captured in.
  Formatters.now = () => DateTime(2026, 12, 14, 9, 30);

  const Size phone = Size(390, 844);

  Future<void> pumpAtPhoneSize(WidgetTester tester) async {
    tester.view.physicalSize = phone * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  /// Image decoding needs real async time; without this the brand icon and
  /// hero watermark paint as empty boxes in goldens (they work fine in the
  /// real app).
  Future<void> precacheBrandIcon(WidgetTester tester) async {
    await tester.runAsync(() async {
      final BuildContext context = tester.element(find.byType(SignaCheckApp));
      await precacheImage(const AssetImage(AppAssets.appIcon), context);
    });
    await tester.pump();
  }

  testWidgets('Splash visual', (WidgetTester tester) async {
    await pumpAtPhoneSize(tester);
    await tester.pumpWidget(const SignaCheckApp());
    await precacheBrandIcon(tester);
    await tester.pump(const Duration(milliseconds: 1200));
    await expectLater(
      find.byType(SignaCheckApp),
      matchesGoldenFile('goldens/splash.png'),
    );
  });

  testWidgets('Login visual', (WidgetTester tester) async {
    await pumpAtPhoneSize(tester);
    await tester.pumpWidget(const SignaCheckApp());
    await precacheBrandIcon(tester);
    await tester.pump(const Duration(milliseconds: 3200));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    await expectLater(
      find.byType(SignaCheckApp),
      matchesGoldenFile('goldens/login.png'),
    );
  });

  testWidgets('Dashboard visual', (WidgetTester tester) async {
    await pumpAtPhoneSize(tester);
    await tester.pumpWidget(const SignaCheckApp());
    await precacheBrandIcon(tester);
    await tester.pump(const Duration(milliseconds: 3200));
    await tester.pumpAndSettle();
    await completeLogin(tester);
    await expectLater(
      find.byType(SignaCheckApp),
      matchesGoldenFile('goldens/dashboard.png'),
    );

    final Offset heroBefore =
        tester.getTopLeft(find.text('Smart Signature Comparison'));
    await tester.drag(
      find.byType(ListView).first,
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    final Offset heroAfter =
        tester.getTopLeft(find.text('Smart Signature Comparison'));

    // The list really scrolled and the lower sections are on screen.
    expect(heroAfter.dy, lessThan(heroBefore.dy - 200));
    expect(find.text('Recent comparisons'), findsOneWidget);
    await expectLater(
      find.byType(SignaCheckApp),
      matchesGoldenFile('goldens/dashboard_scrolled.png'),
    );
  });

  testWidgets('Draw signature visual', (WidgetTester tester) async {
    await pumpAtPhoneSize(tester);
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 3200));
    await tester.pumpAndSettle();
    await completeLogin(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -220));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Draw Signature'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(SignaCheckApp),
      matchesGoldenFile('goldens/draw_signature.png'),
    );
  });

  testWidgets('Upload signature visual', (WidgetTester tester) async {
    await pumpAtPhoneSize(tester);
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 3200));
    await tester.pumpAndSettle();
    await completeLogin(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -220));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Upload Signature'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(SignaCheckApp),
      matchesGoldenFile('goldens/upload_signature.png'),
    );
  });

  testWidgets('Scan signature visual', (WidgetTester tester) async {
    await pumpAtPhoneSize(tester);
    CameraPlatform.instance = FakeCameraPlatform(
      takePictureBytes: buildStrokePhoto(),
    );
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 3200));
    await tester.pumpAndSettle();
    await completeLogin(tester);
    // The scan tile lives in the second row of the feature grid.
    await tester.drag(find.byType(ListView).first, const Offset(0, -380));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan Signature'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(SignaCheckApp),
      matchesGoldenFile('goldens/scan_signature.png'),
    );
  });

  /// Two signature captures in the session so the comparison slots render.
  void fillSession() {
    SignatureSession.reset();
    SignatureSession.drawn = CapturedSignature(
      bytes: buildSignatureCurve(),
      source: SignatureSource.drawn,
      capturedAt: DateTime.now(),
    );
    SignatureSession.uploaded = CapturedSignature(
      bytes: buildSignatureCurve(amplitude: 24, phase: 0.4),
      source: SignatureSource.uploaded,
      capturedAt: DateTime.now(),
    );
  }

  Future<void> openComparison(WidgetTester tester) async {
    await tester.drag(find.byType(ListView).first, const Offset(0, -220));
    await tester.pumpAndSettle();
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

  testWidgets('Comparison screen visual', (WidgetTester tester) async {
    fillSession();
    await pumpAtPhoneSize(tester);
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 3200));
    await tester.pumpAndSettle();
    await completeLogin(tester);
    await openComparison(tester);
    expect(find.text('Signature A'), findsOneWidget);
    expect(find.text('Signature B'), findsOneWidget);
    await expectLater(
      find.byType(SignaCheckApp),
      matchesGoldenFile('goldens/comparison.png'),
    );
  });

  testWidgets('Comparison results visual', (WidgetTester tester) async {
    fillSession();
    await pumpAtPhoneSize(tester);
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 3200));
    await tester.pumpAndSettle();
    await completeLogin(tester);
    await openComparison(tester);

    // The comparison and the history preview encoding both run in real
    // isolates — wait for the results instead of guessing a delay.
    await compareAndWaitForResults(tester);

    // Let the overlay and original previews decode.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Comparison Results'), findsOneWidget);
    expect(find.text('Visual similarity'), findsOneWidget);
    await expectLater(
      find.byType(SignaCheckApp),
      matchesGoldenFile('goldens/comparison_results.png'),
    );
  });
}
