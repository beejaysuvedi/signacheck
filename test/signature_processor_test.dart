import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:signacheck/services/signature_processor.dart';

import 'helpers/test_images.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  img.Image decode(Uint8List bytes) => img.decodeImage(bytes)!;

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
}
