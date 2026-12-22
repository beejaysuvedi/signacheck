import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:signacheck/services/camera_crop.dart';
import 'package:signacheck/services/signature_processor.dart';

import 'helpers/test_images.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  img.Image decode(Uint8List bytes) => img.decodeImage(bytes)!;

  /// Bounding box of the dark ink in [image], as (width, height).
  ({int width, int height}) inkBox(img.Image image) {
    int minX = image.width;
    int minY = image.height;
    int maxX = -1;
    int maxY = -1;
    for (int y = 0; y < image.height; y++) {
      for (int x = 0; x < image.width; x++) {
        final img.Pixel pixel = image.getPixel(x, y);
        final int luminance = (pixel.r.toInt() * 77 +
                pixel.g.toInt() * 150 +
                pixel.b.toInt() * 29) >>
            8;
        if (luminance < 128) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }
    if (maxX < 0) return (width: 0, height: 0);
    return (width: maxX - minX + 1, height: maxY - minY + 1);
  }

  group('SignatureProcessor.dimensions', () {
    test('reports the pixel size of a photo', () {
      final Uint8List photo = buildStrokePhoto(width: 320, height: 200);
      final ({int width, int height}) dims = SignatureProcessor.dimensions(photo);
      expect(dims.width, 320);
      expect(dims.height, 200);
    });

    test('throws FormatException for unreadable bytes', () {
      expect(
        () => SignatureProcessor.dimensions(Uint8List.fromList(<int>[1, 2, 3])),
        throwsFormatException,
      );
    });
  });

  group('SignatureProcessor.process', () {
    test('cleans the background, keeps the ink and trims margins', () {
      final Uint8List photo = buildStrokePhoto(width: 320, height: 200);
      final ProcessedCapture result = SignatureProcessor.process(photo);

      expect(result.hasInk, isTrue);

      final img.Image image = decode(result.png);

      // Trimmed: the crop pulls in around the stroke.
      expect(image.width, lessThan(320));
      expect(image.height, lessThan(200));

      // Background corners are paper-white, even under the gray shadow.
      expect(image.getPixel(0, 0).r, greaterThanOrEqualTo(245));
      expect(image.getPixel(image.width - 1, 0).r, greaterThanOrEqualTo(245));
      expect(image.getPixel(0, image.height - 1).r, greaterThanOrEqualTo(245));

      // The stroke survived as real ink.
      int darkest = 255;
      for (final img.Pixel pixel in image) {
        if (pixel.r < darkest) darkest = pixel.r.toInt();
      }
      expect(darkest, lessThan(80));
    });

    test('never rescales: the stroke keeps its exact pixel size', () {
      final Uint8List photo = buildStrokePhoto(width: 320, height: 200);
      final img.Image before = decode(photo);
      final ProcessedCapture result = SignatureProcessor.process(photo);
      final img.Image after = decode(result.png);

      // Trimming only cuts whitespace around the stroke, so the output
      // can never be larger than the source — nothing is ever upscaled.
      expect(after.width, lessThanOrEqualTo(before.width));
      expect(after.height, lessThanOrEqualTo(before.height));

      // Grayscale, levels and trimming are all per-pixel operations:
      // the stroke's bounding box measures the same before and after
      // (±2 px of anti-aliasing at the threshold), i.e. the pipeline
      // cleans the image without stretching or squashing it.
      final ({int width, int height}) inkBefore = inkBox(before);
      final ({int width, int height}) inkAfter = inkBox(after);
      expect(inkAfter.width, closeTo(inkBefore.width, 2));
      expect(inkAfter.height, closeTo(inkBefore.height, 2));
    });

    test('flags a blank photo instead of pretending it has ink', () {
      final Uint8List photo = buildBlankPhoto();
      final ProcessedCapture result = SignatureProcessor.process(photo);

      expect(result.hasInk, isFalse);
      expect(decode(result.png).width, 160);
    });

    test('a quad over empty paper reports no ink', () {
      final Uint8List photo = buildStrokePhoto(width: 320, height: 200);
      final ProcessedCapture result = SignatureProcessor.process(
        photo,
        quad: const SignatureQuad(
          topLeft: QuadPoint(0.0, 0.0),
          topRight: QuadPoint(0.2, 0.0),
          bottomRight: QuadPoint(0.2, 0.2),
          bottomLeft: QuadPoint(0.0, 0.2),
        ),
      );
      expect(result.hasInk, isFalse);
    });

    test('a full quad matches processing without one', () {
      final Uint8List photo = buildStrokePhoto(width: 320, height: 200);
      final ProcessedCapture withQuad = SignatureProcessor.process(
        photo,
        quad: const SignatureQuad.full(),
      );
      final ProcessedCapture withoutQuad = SignatureProcessor.process(photo);

      expect(withQuad.hasInk, withoutQuad.hasInk);
      expect(withQuad.width, withoutQuad.width);
      expect(withQuad.height, withoutQuad.height);
      expect(withQuad.png, withoutQuad.png);
    });

    test('a quad over the stroke keeps the ink after rectify + trim', () {
      final Uint8List photo = buildStrokePhoto(width: 320, height: 200);
      // The stroke sits around the vertical middle of the photo.
      final ProcessedCapture result = SignatureProcessor.process(
        photo,
        quad: const SignatureQuad(
          topLeft: QuadPoint(0.1, 0.25),
          topRight: QuadPoint(0.9, 0.25),
          bottomRight: QuadPoint(0.9, 0.75),
          bottomLeft: QuadPoint(0.1, 0.75),
        ),
      );
      expect(result.hasInk, isTrue);
      final img.Image image = decode(result.png);
      int darkest = 255;
      for (final img.Pixel pixel in image) {
        if (pixel.r < darkest) darkest = pixel.r.toInt();
      }
      expect(darkest, lessThan(80));
    });

    test('throws FormatException for unreadable bytes', () {
      expect(
        () => SignatureProcessor.process(Uint8List.fromList(<int>[9, 9, 9])),
        throwsFormatException,
      );
    });
  });

  group('SignatureProcessor.transform', () {
    test('rotate 90 swaps the pixel dimensions', () {
      final Uint8List photo = buildStrokePhoto(width: 320, height: 200);
      final Uint8List rotated = SignatureProcessor.transform(
        photo,
        rotationDegrees: 90,
      );
      final ({int width, int height}) dims = SignatureProcessor.dimensions(
        rotated,
      );
      expect(dims.width, 200);
      expect(dims.height, 320);
    });

    test('rotate 180 keeps the pixel dimensions', () {
      final Uint8List photo = buildStrokePhoto(width: 320, height: 200);
      final Uint8List rotated = SignatureProcessor.transform(
        photo,
        rotationDegrees: 180,
      );
      final ({int width, int height}) dims = SignatureProcessor.dimensions(
        rotated,
      );
      expect(dims.width, 320);
      expect(dims.height, 200);
    });

    test('flip mirrors the ink to the other side', () {
      final Uint8List photo = buildStrokePhoto(width: 320, height: 200);
      final Uint8List flipped = SignatureProcessor.transform(
        photo,
        flipHorizontal: true,
      );
      final img.Image before = decode(photo);
      final img.Image after = decode(flipped);

      expect(after.width, before.width);
      expect(after.height, before.height);

      // Every pixel must land mirrored across the vertical axis.
      for (int y = 0; y < before.height; y += 7) {
        for (int x = 0; x < before.width; x += 11) {
          expect(
            after.getPixel(x, y).r,
            before.getPixel(before.width - 1 - x, y).r,
            reason: 'pixel ($x, $y) should mirror',
          );
        }
      }

      // The sine stroke is phase-shifted, so the mirrored image must
      // differ from the original (a no-op flip would fail this).
      bool differs = false;
      for (int y = 0; y < before.height && !differs; y += 3) {
        for (int x = 0; x < before.width; x += 3) {
          if (after.getPixel(x, y).r != before.getPixel(x, y).r) {
            differs = true;
            break;
          }
        }
      }
      expect(differs, isTrue);
    });

    test('no-op transform returns the original bytes', () {
      final Uint8List photo = buildBlankPhoto();
      expect(SignatureProcessor.transform(photo), same(photo));
    });
  });

  group('SignatureProcessor.cropToGuide', () {
    // Helper: darkest pixel in a region (255 when the region is white).
    int darkest(img.Image image, {int inset = 0}) {
      int min = 255;
      for (int y = inset; y < image.height - inset; y++) {
        for (int x = inset; x < image.width - inset; x++) {
          final int v = image.getPixel(x, y).r.toInt();
          if (v < min) min = v;
        }
      }
      return min;
    }

    // Helper: darkest pixel in one of the four corner blocks.
    int darkestCorner(img.Image image, {required int x0, required int y0}) {
      int min = 255;
      for (int y = y0; y < y0 + 24 && y < image.height; y++) {
        for (int x = x0; x < x0 + 24 && x < image.width; x++) {
          final int v = image.getPixel(x, y).r.toInt();
          if (v < min) min = v;
        }
      }
      return min;
    }

    test('keeps only the framed region and leaves the photo untouched', () {
      final Uint8List photo = buildMarkedPhoto(); // 640x480
      const double previewWidth = 640;
      const double previewHeight = 480;
      final CropBox guide = guideFrame(previewWidth, previewHeight);

      final ({
        Uint8List photo,
        int photoWidth,
        int photoHeight,
        Uint8List crop,
        int cropWidth,
        int cropHeight,
      }) result = SignatureProcessor.cropToGuide(
        photo,
        guide: guide,
        previewWidth: previewWidth,
        previewHeight: previewHeight,
      );

      // The original is preserved whole — the crop is a separate copy.
      final img.Image full = decode(result.photo);
      expect(full.width, 640);
      expect(full.height, 480);
      expect(
        darkestCorner(full, x0: 0, y0: 0),
        lessThan(100),
        reason: 'the original must keep its corner marker',
      );

      // The crop is exactly the guide's rectangle, scaled uniformly.
      final CropBox box = photoCropRect(
        guide: guide,
        previewWidth: previewWidth,
        previewHeight: previewHeight,
        imageWidth: 640,
        imageHeight: 480,
      );
      final ({int left, int top, int width, int height}) px = cropPixels(
        box,
        640,
        480,
      );
      expect(result.cropWidth, px.width);
      expect(result.cropHeight, px.height);
      expect(result.cropWidth, greaterThan(0));
      expect(result.cropHeight, greaterThan(0));

      // Signature kept (dark ink in the middle)...
      final img.Image cut = decode(result.crop);
      expect(cut.width, result.cropWidth);
      expect(cut.height, result.cropHeight);
      expect(darkest(cut, inset: 4), lessThan(100));

      // ...corner markers gone: every crop corner is clean paper.
      expect(darkestCorner(cut, x0: 0, y0: 0), greaterThan(200));
      expect(darkestCorner(cut, x0: cut.width - 24, y0: 0), greaterThan(200));
      expect(darkestCorner(cut, x0: 0, y0: cut.height - 24), greaterThan(200));
      expect(
        darkestCorner(cut, x0: cut.width - 24, y0: cut.height - 24),
        greaterThan(200),
      );
    });

    test('portrait preview and landscape photo crop without distortion', () {
      // The preview is taller than the photo: aspect reconciliation must
      // scale both axes by the same factor, so the crop keeps the guide's
      // shape instead of stretching it.
      const double previewWidth = 390;
      const double previewHeight = 600;
      final CropBox guide = guideFrame(previewWidth, previewHeight);

      const List<(int, int)> photos = <(int, int)>[
        (640, 480),
        (4000, 3000),
        (1080, 1920),
        (1920, 1080),
      ];
      for (final (int iw, int ih) in photos) {
        final Uint8List photo = buildMarkedPhoto(width: iw, height: ih);
        final ({
          Uint8List photo,
          int photoWidth,
          int photoHeight,
          Uint8List crop,
          int cropWidth,
          int cropHeight,
        }) result = SignatureProcessor.cropToGuide(
          photo,
          guide: guide,
          previewWidth: previewWidth,
          previewHeight: previewHeight,
        );
        final String where = 'photo ${iw}x$ih';

        expect(result.photoWidth, iw, reason: where);
        expect(result.photoHeight, ih, reason: where);

        // Inside the photo...
        expect(result.cropWidth, greaterThan(0), reason: where);
        expect(result.cropHeight, greaterThan(0), reason: where);
        expect(result.cropWidth, lessThanOrEqualTo(iw), reason: where);
        expect(result.cropHeight, lessThanOrEqualTo(ih), reason: where);

        // ...and the guide scaled by photo/preview on both axes, so the
        // proportions of the framed region survive the crop.
        final double scale = iw / previewWidth;
        expect(
          result.cropWidth,
          closeTo(guide.width * scale, 3),
          reason: where,
        );
        expect(
          result.cropHeight,
          closeTo(guide.height * scale, 3),
          reason: where,
        );
        expect(
          result.cropWidth / result.cropHeight,
          closeTo(guide.width / guide.height, 0.05),
          reason: where,
        );
      }
    });

    test('EXIF orientation is baked before the crop is measured', () {
      // Landscape sensor data tagged as "rotate 90 to display upright":
      // the crop must be measured on the upright (portrait) image.
      final Uint8List tagged = _buildExifPhoto(640, 480, orientation: 6);
      final CropBox guide = guideFrame(390, 600);

      final ({
        Uint8List photo,
        int photoWidth,
        int photoHeight,
        Uint8List crop,
        int cropWidth,
        int cropHeight,
      }) result = SignatureProcessor.cropToGuide(
        tagged,
        guide: guide,
        previewWidth: 390,
        previewHeight: 600,
      );

      expect(result.photoWidth, 480); // rotated upright
      expect(result.photoHeight, 640);
      expect(result.cropWidth, lessThanOrEqualTo(480));
      expect(result.cropHeight, lessThanOrEqualTo(640));
      expect(decode(result.crop).width, result.cropWidth);
      expect(decode(result.crop).height, result.cropHeight);
    });

    test('a capture on its side is rotated before cropping', () {
      // Untagged landscape JPEG against a portrait preview: the guard
      // stands it up first, so the crop is measured on the upright image.
      final Uint8List photo = buildMarkedPhoto(width: 640, height: 480);
      const double previewWidth = 390;
      const double previewHeight = 600;

      final ({
        Uint8List photo,
        int photoWidth,
        int photoHeight,
        Uint8List crop,
        int cropWidth,
        int cropHeight,
      }) rotated = SignatureProcessor.cropToGuide(
        photo,
        guide: guideFrame(previewWidth, previewHeight),
        previewWidth: previewWidth,
        previewHeight: previewHeight,
        rotationDegrees: 90,
      );
      expect(rotated.photoWidth, 480);
      expect(rotated.photoHeight, 640);
      expect(rotated.cropWidth, lessThanOrEqualTo(480));
      expect(rotated.cropHeight, lessThanOrEqualTo(640));

      // Same photo, same rotation offered, but the preview and the photo
      // already agree: no rotation may happen (correct EXIF wins).
      final ({
        Uint8List photo,
        int photoWidth,
        int photoHeight,
        Uint8List crop,
        int cropWidth,
        int cropHeight,
      }) untouched = SignatureProcessor.cropToGuide(
        photo,
        guide: guideFrame(640, 480),
        previewWidth: 640,
        previewHeight: 480,
        rotationDegrees: 90,
      );
      expect(untouched.photoWidth, 640);
      expect(untouched.photoHeight, 480);
    });

    test('unreadable bytes raise FormatException', () {
      expect(
        () => SignatureProcessor.cropToGuide(
          Uint8List.fromList(<int>[1, 2, 3]),
          guide: guideFrame(390, 600),
          previewWidth: 390,
          previewHeight: 600,
        ),
        throwsFormatException,
      );
    });
  });
}

/// A marked photo encoded as JPEG with an EXIF [orientation] tag, the way
/// a camera that rotates its output writes it.
Uint8List _buildExifPhoto(int width, int height, {required int orientation}) {
  final Uint8List png = buildMarkedPhoto(width: width, height: height);
  final img.Image image = img.decodeImage(png)!;
  image.exif.imageIfd.orientation = orientation;
  return Uint8List.fromList(img.JpegEncoder(quality: 92).encode(image));
}
