import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';
import 'package:signacheck/utils/app_assets.dart';

import 'helpers/fake_camera_platform.dart';
import 'helpers/test_images.dart';

/// Golden tests double as visual checks: run
/// `flutter test --update-goldens` to render the screens to PNG and inspect
/// them for spacing/alignment problems.
void main() {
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

  testWidgets('Dashboard visual', (WidgetTester tester) async {
    await pumpAtPhoneSize(tester);
    await tester.pumpWidget(const SignaCheckApp());
    await precacheBrandIcon(tester);
    await tester.pump(const Duration(milliseconds: 3200));
    await tester.pumpAndSettle();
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
}
