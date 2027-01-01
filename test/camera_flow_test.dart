import 'dart:typed_data';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';
import 'package:signacheck/models/captured_signature.dart';
import 'package:signacheck/services/signature_session.dart';

import 'helpers/async_helper.dart';
import 'helpers/fake_camera_platform.dart';
import 'helpers/login_helper.dart';
import 'helpers/test_images.dart';
import 'helpers/test_storage.dart';

void main() {
  setUp(primeStorage);
  const Size phone = Size(390, 844);

  Future<void> pumpAtPhoneSize(WidgetTester tester) async {
    tester.view.physicalSize = phone * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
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

  FakeCameraPlatform installFake({
    Uint8List? takePictureBytes,
    CameraException? createCameraError,
  }) {
    final FakeCameraPlatform fake = FakeCameraPlatform(
      takePictureBytes: takePictureBytes,
      createCameraError: createCameraError,
    );
    CameraPlatform.instance = fake;
    return fake;
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 3200));
    await tester.pumpAndSettle();
    await completeLogin(tester);
  }

  Future<void> openScanScreen(WidgetTester tester) async {
    await tester.drag(find.byType(ListView).first, const Offset(0, -260));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan Signature'));
    await settle(tester);
  }

  testWidgets('Scan flow: capture, process, use signature', (tester) async {
    await pumpAtPhoneSize(tester);
    final FakeCameraPlatform fake = installFake(
      takePictureBytes: buildStrokePhoto(),
    );
    await pumpApp(tester);

    await openScanScreen(tester);

    // Live stage with the framing guide and shutter.
    expect(find.byKey(const ValueKey('camera-shutter')), findsOneWidget);
    expect(find.text('Center the signature inside the frame'), findsOneWidget);
    expect(find.byKey(const ValueKey('close-camera')), findsOneWidget);
    expect(find.byKey(const ValueKey('toggle-flash')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('camera-shutter')));
    await settle(tester);

    // Review shows the original photo with the framed rectangle on top
    // and the cropped region underneath it.
    expect(find.byKey(const ValueKey('original-with-guide')), findsOneWidget);
    expect(find.byKey(const ValueKey('cropped-preview')), findsOneWidget);
    expect(find.text('Check Crop'), findsOneWidget);
    expect(find.byKey(const ValueKey('accept-crop')), findsOneWidget);
    expect(find.byKey(const ValueKey('adjust-crop')), findsOneWidget);
    expect(find.byKey(const ValueKey('retake-from-review')), findsOneWidget);
    expect(find.text('CROPPED RESULT'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('cropped-dimensions')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('accept-crop')));
    await settle(tester);

    // Enhanced result preview.
    expect(find.byKey(const ValueKey('processed-preview')), findsOneWidget);
    expect(find.text('Photo scan'), findsOneWidget);
    expect(find.text('Scanned Signature'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('use-scanned-signature')));
    await settle(tester);

    expect(SignatureSession.scanned, isNotNull);
    expect(SignatureSession.scanned!.source, SignatureSource.scanned);
    expect(fake.takePictureCalls, 1);

    SignatureSession.reset();
  });

  testWidgets('Review: adjust crop opens the editor on the whole photo',
      (tester) async {
    await pumpAtPhoneSize(tester);
    installFake(takePictureBytes: buildStrokePhoto());
    await pumpApp(tester);

    await openScanScreen(tester);
    await tester.tap(find.byKey(const ValueKey('camera-shutter')));
    await settle(tester);
    expect(find.byKey(const ValueKey('original-with-guide')), findsOneWidget);

    // "Adjust crop" hands the untouched original to the quad editor.
    await tester.tap(find.byKey(const ValueKey('adjust-crop')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('photo-under-edit')), findsOneWidget);
    expect(find.byKey(const ValueKey('quad-handle-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('quad-handle-3')), findsOneWidget);
    expect(find.text('Adjust Crop'), findsOneWidget);
    expect(find.byKey(const ValueKey('original-with-guide')), findsNothing);

    // Processing runs in a real isolate and shows an indeterminate
    // spinner while it works, so wait for the preview instead of
    // pumping blindly (a fixed delay expires under load and
    // pumpAndSettle then spins on the spinner until it times out —
    // see helpers/async_helper.dart).
    await tester.tap(find.byKey(const ValueKey('process-signature')));
    await pumpUntil(
      tester,
      () => find.byKey(const ValueKey('processed-preview')).evaluate().isNotEmpty,
      reason: 'the processed preview after "Process signature"',
    );

    expect(find.byKey(const ValueKey('processed-preview')), findsOneWidget);

    SignatureSession.reset();
  });

  testWidgets('Review: retake goes back to the live camera', (tester) async {
    await pumpAtPhoneSize(tester);
    final FakeCameraPlatform fake = installFake(
      takePictureBytes: buildStrokePhoto(),
    );
    await pumpApp(tester);

    await openScanScreen(tester);
    await tester.tap(find.byKey(const ValueKey('camera-shutter')));
    await settle(tester);
    expect(find.byKey(const ValueKey('original-with-guide')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('retake-from-review')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('camera-shutter')), findsOneWidget);
    expect(find.text('Center the signature inside the frame'), findsOneWidget);
    expect(find.byKey(const ValueKey('original-with-guide')), findsNothing);
    expect(fake.takePictureCalls, 1);
  });

  testWidgets('Permission denial shows retry and recovers', (tester) async {
    await pumpAtPhoneSize(tester);
    final FakeCameraPlatform fake = installFake(
      createCameraError: CameraException(
        'CameraAccessDenied',
        'Camera access permission was denied.',
      ),
    );
    await pumpApp(tester);

    await openScanScreen(tester);

    expect(find.text('Camera access needed'), findsOneWidget);
    expect(find.byKey(const ValueKey('camera-permission-retry')), findsOneWidget);
    expect(find.byKey(const ValueKey('camera-shutter')), findsNothing);

    // Grant the permission (clear the simulated error) and retry.
    fake.createCameraError = null;
    await tester.tap(find.byKey(const ValueKey('camera-permission-retry')));
    await settle(tester);

    expect(find.text('Camera access needed'), findsNothing);
    expect(find.byKey(const ValueKey('camera-shutter')), findsOneWidget);
    expect(fake.createCameraCalls, greaterThanOrEqualTo(2));
  });

  testWidgets('Blank photo warns and keeps the review open', (tester) async {
    await pumpAtPhoneSize(tester);
    installFake(takePictureBytes: buildBlankPhoto());
    await pumpApp(tester);

    await openScanScreen(tester);
    await tester.tap(find.byKey(const ValueKey('camera-shutter')));
    await settle(tester);
    expect(find.byKey(const ValueKey('cropped-preview')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('accept-crop')));
    await settle(tester);

    expect(find.byKey(const ValueKey('processed-preview')), findsNothing);
    expect(find.byKey(const ValueKey('cropped-preview')), findsOneWidget);
    expect(
      find.text(
        'No signature found in the photo. Move closer or brighten the '
        'lighting, then try again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Home Scan tile opens the camera screen', (tester) async {
    await pumpAtPhoneSize(tester);
    installFake(takePictureBytes: buildStrokePhoto());
    await pumpApp(tester);

    await openScanScreen(tester);

    expect(find.byKey(const ValueKey('camera-shutter')), findsOneWidget);
    expect(find.text('Scan Signature'), findsWidgets);

    // Back out and confirm the session was untouched.
    await tester.tap(find.byKey(const ValueKey('close-camera')));
    await settle(tester);
    expect(SignatureSession.scanned, isNull);
  });

  testWidgets('Torch toggle flips the flash mode', (tester) async {
    await pumpAtPhoneSize(tester);
    final FakeCameraPlatform fake = installFake(
      takePictureBytes: buildStrokePhoto(),
    );
    await pumpApp(tester);
    await openScanScreen(tester);

    expect(fake.lastFlashMode, isNull);
    await tester.tap(find.byKey(const ValueKey('toggle-flash')));
    await settle(tester);
    expect(fake.lastFlashMode, FlashMode.torch);

    await tester.tap(find.byKey(const ValueKey('toggle-flash')));
    await settle(tester);
    expect(fake.lastFlashMode, FlashMode.off);
  });
}
