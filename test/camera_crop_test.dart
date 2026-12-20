import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/services/camera_crop.dart';

/// The framing guide and the rectangle of the original photo it maps to.
///
/// What has to hold for the scan to be trustworthy:
///
///  * the guide always fits inside the live preview, on any screen shape,
///  * the crop is a uniform scaling of the framed region — never a
///    stretch, never a squash, whatever the preview and photo resolutions
///    and aspect ratios are,
///  * the crop stays inside the photo and is never empty,
///  * a capture that comes back on its side is recognised as such, and a
///    merely different aspect ratio is not.
void main() {
  // Every shape the preview can plausibly take: portrait and landscape
  // phones, tablets, letterboxed and full-bleed, tiny and huge.
  const List<(double, double)> previews = <(double, double)>[
    (337.5, 600), // letterboxed preview on a portrait phone
    (373.0, 663),
    (600, 337.5), // landscape phone
    (390, 844), // full-screen portrait
    (844, 390), // full-screen landscape
    (1024, 768), // tablet 4:3
    (768, 1024),
    (180, 900), // very tall, very narrow
    (900, 180), // very wide, very short
    (48, 32), // tiny
  ];

  // Camera resolutions the capture can come back at, in both shapes.
  const List<(int, int)> photos = <(int, int)>[
    (640, 480),
    (1280, 720),
    (720, 1280),
    (4000, 3000),
    (3000, 4000),
    (1080, 1920),
    (1920, 1080),
    (240, 360),
  ];

  group('guideFrame', () {
    test('always fits inside the preview, whatever the screen shape', () {
      for (final (double w, double h) in previews) {
        final CropBox box = guideFrame(w, h);
        final String where = '${w}x$h';

        expect(box.width, greaterThan(0), reason: where);
        expect(box.height, greaterThan(0), reason: where);
        expect(box.left, greaterThanOrEqualTo(0), reason: where);
        expect(box.top, greaterThanOrEqualTo(0), reason: where);
        expect(box.right, lessThanOrEqualTo(w + 1e-9), reason: where);
        expect(box.bottom, lessThanOrEqualTo(h + 1e-9), reason: where);
      }
    });

    test('keeps the wide signature shape and sits in the middle', () {
      for (final (double w, double h) in previews) {
        final CropBox box = guideFrame(w, h);

        // Centred: the caption tells the user to centre the signature.
        expect((box.left + box.right) / 2, closeTo(w / 2, 1e-9));
        expect((box.top + box.bottom) / 2, closeTo(h / 2, 1e-9));

        // The ratio only bends when the preview is too wide to hold it.
        final bool fits = w * 0.86 / guideAspect <= h * 0.7;
        if (fits) {
          expect(box.width / box.height, closeTo(guideAspect, 1e-9));
        } else {
          expect(box.height, closeTo(h * 0.7, 1e-9));
        }
      }
    });

    test('degenerate sizes give an empty box instead of a crash', () {
      expect(guideFrame(0, 0).width, 0);
      expect(guideFrame(-10, 100).width, 0);
      expect(guideFrame(100, 0).height, 0);
    });
  });

  group('photoCropRect', () {
    test('the crop is a uniform scale of the framed region', () {
      for (final (double pw, double ph) in previews) {
        final CropBox guide = guideFrame(pw, ph);
        for (final (int iw, int ih) in photos) {
          final String where = 'preview ${pw}x$ph, photo ${iw}x$ih';

          final CropBox box = photoCropRect(
            guide: guide,
            previewWidth: pw,
            previewHeight: ph,
            imageWidth: iw,
            imageHeight: ih,
          );

          // Never outside the photo, never empty.
          expect(box.left, greaterThanOrEqualTo(0), reason: where);
          expect(box.top, greaterThanOrEqualTo(0), reason: where);
          expect(box.right, lessThanOrEqualTo(iw.toDouble()), reason: where);
          expect(box.bottom, lessThanOrEqualTo(ih.toDouble()), reason: where);
          expect(box.width, greaterThan(0), reason: where);
          expect(box.height, greaterThan(0), reason: where);

          // The whole crop is the framed region blown up by one single
          // factor — the horizontal and the vertical scale are the same
          // number, which is exactly what "not stretched" means.
          final double scaleX = box.width / guide.width;
          final double scaleY = box.height / guide.height;
          expect(scaleY, closeTo(scaleX, 1e-6), reason: where);
          expect(scaleX, closeTo(iw / pw, 1e-6), reason: where);
        }
      }
    });

    test('the centre of the frame lands on the centre of the photo', () {
      // The preview and the photo are centred views of the same scene, so
      // a frame around the middle of the preview crops around the middle
      // of the photo — every time, at every resolution.
      for (final (double pw, double ph) in previews) {
        final CropBox guide = guideFrame(pw, ph);
        for (final (int iw, int ih) in photos) {
          final CropBox box = photoCropRect(
            guide: guide,
            previewWidth: pw,
            previewHeight: ph,
            imageWidth: iw,
            imageHeight: ih,
          );
          expect(
            (box.left + box.right) / 2,
            closeTo(iw / 2, 1e-6),
            reason: 'preview ${pw}x$ph, photo ${iw}x$ih',
          );
          expect(
            (box.top + box.bottom) / 2,
            closeTo(ih / 2, 1e-6),
            reason: 'preview ${pw}x$ph, photo ${iw}x$ih',
          );
        }
      }
    });

    test('a guide wider than the photo preview is trimmed to the preview', () {
      // Letterboxed preview: part of the guide sits on black bars that
      // carry no image data. Only the part on the preview may be cropped.
      const CropBox guide = CropBox(-40, -30, 430, 630); // spills on all sides
      final CropBox box = photoCropRect(
        guide: guide,
        previewWidth: 390,
        previewHeight: 600,
        imageWidth: 780,
        imageHeight: 1200,
      );

      expect(box.left, 0);
      expect(box.top, 0);
      expect(box.right, 780);
      expect(box.bottom, 1200);
    });

    test('a mismatched aspect ratio pulls the frame towards the centre', () {
      // Portrait 16:9 preview against a taller 4:3 photo: the photo shows
      // more of the scene above and below, so the same frame covers a
      // smaller share of its height — centred, not shifted.
      const CropBox guide = CropBox(97.5, 270, 292.5, 330); // 196x60, centred
      final CropBox box = photoCropRect(
        guide: guide,
        previewWidth: 390,
        previewHeight: 600,
        imageWidth: 1200,
        imageHeight: 900,
      );

      // Horizontal maps straight across (shared field of view).
      expect(box.left, closeTo(97.5 * 1200 / 390, 1e-6));
      expect(box.right, closeTo(292.5 * 1200 / 390, 1e-6));

      // Vertical is pulled towards the centre by photo/preview aspect.
      const double scale = (1200 / 900) / (390 / 600);
      expect(box.top, closeTo((0.5 + (270 / 600 - 0.5) * scale) * 900, 1e-6));
      expect(box.bottom, closeTo((0.5 + (330 / 600 - 0.5) * scale) * 900, 1e-6));

      // ...and still a uniform scale of the guide, so nothing is squashed.
      expect(
        box.height / guide.height,
        closeTo(box.width / guide.width, 1e-6),
      );
    });

    test('a frame that maps past the photo edge is clamped to the photo', () {
      const CropBox guide = CropBox(39, 12, 351, 588); // nearly the whole frame
      final CropBox box = photoCropRect(
        guide: guide,
        previewWidth: 390,
        previewHeight: 600,
        imageWidth: 400, // much wider than tall than the preview
        imageHeight: 100,
      );

      expect(box.left, greaterThanOrEqualTo(0));
      expect(box.top, greaterThanOrEqualTo(0));
      expect(box.right, lessThanOrEqualTo(400));
      expect(box.bottom, lessThanOrEqualTo(100));
      expect(box.top, 0); // clamped: the frame reached past the top
      expect(box.bottom, 100); // ...and past the bottom
    });

    test('a missing measurement falls back to the whole photo', () {
      const CropBox guide = CropBox(10, 10, 100, 40);
      final CropBox box = photoCropRect(
        guide: guide,
        previewWidth: 0,
        previewHeight: 0,
        imageWidth: 640,
        imageHeight: 480,
      );
      expect(box.left, 0);
      expect(box.top, 0);
      expect(box.right, 640);
      expect(box.bottom, 480);
    });
  });

  group('cropPixels', () {
    test('rounds outwards so nothing on the edge is clipped', () {
      final ({int left, int top, int width, int height}) px = cropPixels(
        const CropBox(10.4, 20.6, 110.4, 220.6),
        1000,
        1000,
      );
      expect(px.left, 10); // floor
      expect(px.top, 20); // floor
      expect(px.left + px.width, 111); // ceil
      expect(px.top + px.height, 221); // ceil
    });

    test('stays inside the image and never collapses', () {
      final ({int left, int top, int width, int height}) outside = cropPixels(
        const CropBox(-50, -50, 5000, 5000),
        640,
        480,
      );
      expect(outside.left, 0);
      expect(outside.top, 0);
      expect(outside.width, 640);
      expect(outside.height, 480);

      final ({int left, int top, int width, int height}) hairline = cropPixels(
        const CropBox(100.01, 100.01, 100.02, 100.02),
        640,
        480,
      );
      expect(hairline.width, greaterThanOrEqualTo(1));
      expect(hairline.height, greaterThanOrEqualTo(1));
      expect(hairline.left + hairline.width, lessThanOrEqualTo(640));
      expect(hairline.top + hairline.height, lessThanOrEqualTo(480));
    });

    test('every combination of screen and resolution yields a valid box', () {
      for (final (double pw, double ph) in previews) {
        final CropBox guide = guideFrame(pw, ph);
        for (final (int iw, int ih) in photos) {
          final CropBox box = photoCropRect(
            guide: guide,
            previewWidth: pw,
            previewHeight: ph,
            imageWidth: iw,
            imageHeight: ih,
          );
          final ({int left, int top, int width, int height}) px = cropPixels(
            box,
            iw,
            ih,
          );
          final String where = 'preview ${pw}x$ph, photo ${iw}x$ih';

          expect(px.width, greaterThanOrEqualTo(1), reason: where);
          expect(px.height, greaterThanOrEqualTo(1), reason: where);
          expect(px.left, greaterThanOrEqualTo(0), reason: where);
          expect(px.top, greaterThanOrEqualTo(0), reason: where);
          expect(px.left + px.width, lessThanOrEqualTo(iw), reason: where);
          expect(px.top + px.height, lessThanOrEqualTo(ih), reason: where);
        }
      }
    });
  });

  group('rotation detection', () {
    test('a capture on its side is recognised', () {
      // Portrait preview, landscape photo (and the other way round): the
      // same scene cannot be both, so the JPEG is missing its EXIF tag.
      expect(
        captureLooksRotated(previewAspect: 0.5625, photoAspect: 1.778),
        isTrue,
      );
      expect(
        captureLooksRotated(previewAspect: 1.778, photoAspect: 0.5625),
        isTrue,
      );
      expect(
        captureLooksRotated(previewAspect: 0.75, photoAspect: 1.333),
        isTrue,
      );
    });

    test('a merely different aspect ratio is left alone', () {
      // Both landscape or both portrait: different crops, not a rotation.
      expect(
        captureLooksRotated(previewAspect: 1.778, photoAspect: 1.333),
        isFalse,
      );
      expect(
        captureLooksRotated(previewAspect: 0.5625, photoAspect: 0.75),
        isFalse,
      );
      expect(
        captureLooksRotated(previewAspect: 1.333, photoAspect: 1.778),
        isFalse,
      );
      // Near-square against near-square is too close to call.
      expect(
        captureLooksRotated(previewAspect: 0.95, photoAspect: 1.05),
        isFalse,
      );
      // Matching aspects never count as rotated.
      expect(
        captureLooksRotated(previewAspect: 0.5625, photoAspect: 0.5625),
        isFalse,
      );
      // Missing measurements must not trigger anything.
      expect(
        captureLooksRotated(previewAspect: 0, photoAspect: 1.778),
        isFalse,
      );
      expect(
        captureLooksRotated(previewAspect: 0.5625, photoAspect: 0),
        isFalse,
      );
    });

    test('the correction follows the sensor and how the device is held', () {
      // Sensor natural orientation is landscape (90°) on almost every
      // phone: held upright, an untagged JPEG needs a quarter turn.
      expect(
        captureRotationDegrees(
          sensorOrientation: 90,
          deviceOrientationDegrees: 0,
        ),
        90,
      );
      // Held sideways the sensor is already aligned with the screen.
      expect(
        captureRotationDegrees(
          sensorOrientation: 90,
          deviceOrientationDegrees: 90,
        ),
        0,
      );
      expect(
        captureRotationDegrees(
          sensorOrientation: 90,
          deviceOrientationDegrees: 270,
        ),
        180,
      );
      // Sensors mounted the other way round.
      expect(
        captureRotationDegrees(
          sensorOrientation: 270,
          deviceOrientationDegrees: 0,
        ),
        270,
      );
      expect(
        captureRotationDegrees(
          sensorOrientation: 0,
          deviceOrientationDegrees: 0,
        ),
        0,
      );
    });
  });
}
