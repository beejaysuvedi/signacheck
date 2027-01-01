import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:signacheck/main.dart';

import 'helpers/async_helper.dart';
import 'helpers/fake_camera_platform.dart';
import 'helpers/login_helper.dart';
import 'helpers/test_images.dart';
import 'helpers/test_storage.dart';

// Progress lines are the point of this test: they report where each
// evidence file came from while it runs.
// ignore_for_file: avoid_print

/// Evidence for the guided crop: drives the real scan screen with a photo
/// that carries a signature stroke in the middle and a marker block in
/// each corner, then saves the three pictures the fix is about:
///
///  1. `1_original_camera_photo.png` — what the camera handed over,
///  2. `2_framed_rectangle.png` — the original with the guide rectangle
///     exactly as the screen paints it,
///  3. `3_cropped_result.png` — the crop the screen passes to the
///     processor (the markers must be gone, the stroke must be there).
///
/// Output goes to `$CROP_EVIDENCE_DIR`, or `test/evidence` by default.
void main() {
  setUp(primeStorage);
  const Size phone = Size(390, 844);

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
  }

  // Darkest pixel in a square block — used to look for the markers.
  int darkestAt(img.Image image, int x0, int y0, int size) {
    int min = 255;
    for (int y = y0; y < y0 + size && y < image.height; y++) {
      for (int x = x0; x < x0 + size && x < image.width; x++) {
        final int v = image.getPixel(x, y).r.toInt();
        if (v < min) min = v;
      }
    }
    return min;
  }

  testWidgets('scan saves only the framed area of the photo', (tester) async {
    tester.view.physicalSize = phone * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    // Portrait photo, as a phone camera with correct EXIF produces it.
    final Uint8List original = buildMarkedPhoto(width: 480, height: 640);
    CameraPlatform.instance = FakeCameraPlatform(takePictureBytes: original);

    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 3200));
    await tester.pumpAndSettle();
    await completeLogin(tester);

    await tester.drag(find.byType(ListView).first, const Offset(0, -260));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan Signature'));
    await settle(tester);

    final Size preview = tester.getSize(find.byType(CameraPreview));

    await tester.tap(find.byKey(const ValueKey('camera-shutter')));
    // The crop runs in a real isolate and the review is built when it
    // finishes — a fixed delay expires under load, so poll for the
    // cropped preview instead (see helpers/async_helper.dart).
    await pumpUntil(
      tester,
      () =>
          find.byKey(const ValueKey('cropped-preview')).evaluate().isNotEmpty,
      reason: 'the cropped preview after the shutter',
    );

    // The cropped result the screen hands to the processor.
    final Image croppedWidget = tester.widget<Image>(
      find.byKey(const ValueKey('cropped-preview')),
    );
    final Uint8List cropped =
        (croppedWidget.image as MemoryImage).bytes;

    final String dir =
        Platform.environment['CROP_EVIDENCE_DIR'] ?? 'test/evidence';
    Directory(dir).createSync(recursive: true);

    // 1. The original camera photo, untouched.
    File('$dir/1_original_camera_photo.png').writeAsBytesSync(original);

    // The review is built after the crop isolate finishes, which happens
    // inside `settle()`'s real-async window — so the photo's codec only
    // starts on a later pump, and widget tests make no real progress
    // outside `runAsync`. Wait for the decoded frame to arrive (the same
    // thing golden capture relies on) or the boundary would rasterize
    // the empty stack behind the image.
    final Image photoWidget = tester.widget<Image>(
      find.descendant(
        of: find.byKey(const ValueKey('original-with-guide')),
        matching: find.byType(Image),
      ),
    );
    await tester.runAsync<void>(() async {
      final ImageStream stream =
          photoWidget.image.resolve(ImageConfiguration.empty);
      final Completer<void> decoded = Completer<void>();
      final ImageStreamListener listener = ImageStreamListener(
        (ImageInfo info, bool _) {
          if (!decoded.isCompleted) decoded.complete();
        },
      );
      stream.addListener(listener);
      try {
        await decoded.future.timeout(const Duration(seconds: 5));
      } finally {
        stream.removeListener(listener);
      }
    });
    await tester.pump();

    // 2. The original with the rectangle, captured straight from the
    //    widget tree so it is exactly what the user saw. `toImage`
    //    finishes when the frame is drawn, so it is started first and the
    //    frame is pumped — the way golden capture does it. Waiting for it
    //    inside `runAsync` never draws a frame and hangs.
    final RenderRepaintBoundary boundary =
        tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('original-with-guide')),
    );
    print('evidence: rasterizing the framed rectangle');
    final Future<ui.Image> pending = boundary.toImage(pixelRatio: 1);
    await tester.pump();
    final ui.Image painted = await pending;
    expect(painted, isNotNull, reason: 'could not rasterize the review');
    print('evidence: reading pixels back');
    // Encoding needs the raster thread, so it runs in the real-async zone
    // (the same thing golden capture does with the image it rasterized).
    final ByteData? png = await tester.runAsync<ByteData>(() async {
      final ByteData? data = await painted
          .toByteData(format: ui.ImageByteFormat.png);
      return data!;
    });
    File('$dir/2_framed_rectangle.png')
        .writeAsBytesSync(png!.buffer.asUint8List());
    painted.dispose();
    print('evidence: rectangle written');

    // 3. The cropped result.
    File('$dir/3_cropped_result.png').writeAsBytesSync(cropped);

    // The crop really is the framed region: the signature stroke in the
    // middle survives, the corner markers outside the frame do not.
    final img.Image cut = img.decodeImage(cropped)!;
    final img.Image full = img.decodeImage(original)!;
    const int marker = 24; // buildMarkedPhoto corner blocks

    expect(darkestAt(full, 0, 0, marker), lessThan(100),
        reason: 'original keeps its marker');
    expect(darkestAt(cut, 0, 0, marker), greaterThan(200),
        reason: 'crop lost the top-left marker');
    expect(
      darkestAt(cut, cut.width - marker, 0, marker),
      greaterThan(200),
      reason: 'crop lost the top-right marker',
    );
    expect(
      darkestAt(cut, 0, cut.height - marker, marker),
      greaterThan(200),
      reason: 'crop lost the bottom-left marker',
    );
    expect(
      darkestAt(cut, cut.width - marker, cut.height - marker, marker),
      greaterThan(200),
      reason: 'crop lost the bottom-right marker',
    );
    expect(darkestAt(cut, 4, 4, cut.width - 8), lessThan(100),
        reason: 'crop kept the signature stroke');

    print(
      'evidence: preview ${preview.width.toStringAsFixed(1)}x'
      '${preview.height.toStringAsFixed(1)} -> crop '
      '${cut.width}x${cut.height} written to $dir',
    );
  });
}
