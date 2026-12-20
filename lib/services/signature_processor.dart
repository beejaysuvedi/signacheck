import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'camera_crop.dart';

/// One corner of a crop region, normalized to 0..1 of the photo.
class QuadPoint {
  const QuadPoint(this.x, this.y);

  final double x;
  final double y;

  @override
  bool operator ==(Object other) =>
      other is QuadPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);
}

/// Perspective crop quadrilateral over a captured photo, in normalized
/// (0..1) coordinates so it survives any preview size.
class SignatureQuad {
  const SignatureQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  /// The whole photo, no crop.
  const SignatureQuad.full()
      : topLeft = const QuadPoint(0, 0),
        topRight = const QuadPoint(1, 0),
        bottomRight = const QuadPoint(1, 1),
        bottomLeft = const QuadPoint(0, 1);
  final QuadPoint topLeft;
  final QuadPoint topRight;
  final QuadPoint bottomRight;
  final QuadPoint bottomLeft;

  bool get isFull =>
      topLeft.x == 0 &&
      topLeft.y == 0 &&
      topRight.x == 1 &&
      topRight.y == 0 &&
      bottomRight.x == 1 &&
      bottomRight.y == 1 &&
      bottomLeft.x == 0 &&
      bottomLeft.y == 1;

  @override
  bool operator ==(Object other) =>
      other is SignatureQuad &&
      other.topLeft == topLeft &&
      other.topRight == topRight &&
      other.bottomRight == bottomRight &&
      other.bottomLeft == bottomLeft;

  @override
  int get hashCode =>
      Object.hash(topLeft, topRight, bottomRight, bottomLeft);
}

/// Output of [SignatureProcessor.process]: an enhanced PNG plus whether
/// any ink was actually found in the photo.
class ProcessedCapture {
  const ProcessedCapture({
    required this.png,
    required this.width,
    required this.height,
    required this.hasInk,
  });

  final Uint8List png;
  final int width;
  final int height;

  /// False when the photo contains no dark strokes (blank page / covered
  /// lens) — the caller should tell the user to retake the photo.
  final bool hasInk;
}

/// Pure-Dart photo pipeline for camera captures:
/// perspective rectify -> grayscale -> levels stretch (paper becomes white,
/// strokes stay dark, anti-aliasing preserved) -> margin trim -> PNG.
///
/// Every method is static and works on plain byte lists so the heavy steps
/// can be moved to a background isolate with [Isolate.run].
class SignatureProcessor {
  SignatureProcessor._();

  /// Pixel size of a captured photo, decoded in a background isolate so
  /// the UI never stutters on large camera images. EXIF orientation is
  /// baked first, so the reported size is the upright size.
  static ({int width, int height}) dimensions(Uint8List bytes) {
    final img.Image image = _decodeUpright(bytes);
    return (width: image.width, height: image.height);
  }

  /// Rotates / mirrors photo bytes in place of re-capturing, so the bytes
  /// on screen always match the bytes the processor sees. EXIF orientation
  /// is baked in as part of the transform.
  static Uint8List transform(
    Uint8List bytes, {
    int rotationDegrees = 0,
    bool flipHorizontal = false,
  }) {
    final img.Image? decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const FormatException('Could not read this photo.');
    }
    final bool needsBake =
        decoded.exif.imageIfd.hasOrientation &&
        decoded.exif.imageIfd.orientation != 1;
    if (!needsBake && rotationDegrees % 360 == 0 && !flipHorizontal) {
      return bytes;
    }

    img.Image image = needsBake ? img.bakeOrientation(decoded) : decoded;
    if (flipHorizontal) {
      image = img.copyFlip(image, direction: img.FlipDirection.horizontal);
    }
    if (rotationDegrees % 360 != 0) {
      image = img.copyRotate(image, angle: rotationDegrees);
    }
    return Uint8List.fromList(img.encodePng(image));
  }

  /// Bakes EXIF orientation, stands an untagged capture upright and cuts
  /// the region the framing guide covered out of the full-resolution
  /// photo — the whole thing in a single decode and a single encode.
  ///
  /// [guide] is the framing rectangle in camera-preview coordinates and
  /// [previewWidth]/[previewHeight] the size of the preview it was drawn
  /// in (see `camera_crop.dart` for how the three coordinate spaces are
  /// reconciled). [rotationDegrees] is the sensor-based correction to
  /// apply when the capture comes back on its side; it is ignored unless
  /// the photo really is rotated next to the preview, so a correct EXIF
  /// orientation is never overridden.
  ///
  /// Returns the whole upright photo — untouched, for the editor to
  /// re-crop from — and the cropped copy. The crop is a plain rectangular
  /// cut: no rescaling, no resampling and no second compression of the
  /// pixels that are kept.
  static ({
    Uint8List photo,
    int photoWidth,
    int photoHeight,
    Uint8List crop,
    int cropWidth,
    int cropHeight,
  })
  cropToGuide(
    Uint8List bytes, {
    required CropBox guide,
    required double previewWidth,
    required double previewHeight,
    int rotationDegrees = 0,
  }) {
    final img.Image upright = _decodeUpright(bytes);

    img.Image image = upright;
    if (rotationDegrees % 360 != 0 &&
        captureLooksRotated(
          previewAspect: previewWidth / previewHeight,
          photoAspect: upright.width / upright.height,
        )) {
      image = img.copyRotate(upright, angle: rotationDegrees % 360);
    }

    final CropBox box = photoCropRect(
      guide: guide,
      previewWidth: previewWidth,
      previewHeight: previewHeight,
      imageWidth: image.width,
      imageHeight: image.height,
    );
    final ({int left, int top, int width, int height}) pixels = cropPixels(
      box,
      image.width,
      image.height,
    );

    final Uint8List photoBytes = Uint8List.fromList(img.encodePng(image));
    final bool wholePhoto =
        pixels.left == 0 &&
        pixels.top == 0 &&
        pixels.width == image.width &&
        pixels.height == image.height;

    return (
      photo: photoBytes,
      photoWidth: image.width,
      photoHeight: image.height,
      crop: wholePhoto
          ? photoBytes
          : Uint8List.fromList(
              img.encodePng(
                img.copyCrop(
                  image,
                  x: pixels.left,
                  y: pixels.top,
                  width: pixels.width,
                  height: pixels.height,
                ),
              ),
            ),
      cropWidth: pixels.width,
      cropHeight: pixels.height,
    );
  }

  /// Runs the full enhancement pipeline over a captured photo.
  ///
  /// [quad] is a normalized crop region; the default processes the whole
  /// photo. Throws [FormatException] when the bytes are not a readable image.
  static ProcessedCapture process(
    Uint8List bytes, {
    SignatureQuad quad = const SignatureQuad.full(),
  }) {
    img.Image image = _decodeUpright(bytes);

    if (!quad.isFull) {
      final double maxX = (image.width - 1).toDouble();
      final double maxY = (image.height - 1).toDouble();
      image = img.copyRectify(
        image,
        topLeft: img.Point(quad.topLeft.x * maxX, quad.topLeft.y * maxY),
        topRight: img.Point(quad.topRight.x * maxX, quad.topRight.y * maxY),
        bottomLeft: img.Point(quad.bottomLeft.x * maxX, quad.bottomLeft.y * maxY),
        bottomRight:
            img.Point(quad.bottomRight.x * maxX, quad.bottomRight.y * maxY),
        interpolation: img.Interpolation.linear,
      );
    }

    image = img.grayscale(image);
    _stretchToPaper(image);

    final ({img.Image image, bool hasInk}) trimmed = _trimMargins(image);

    return ProcessedCapture(
      png: Uint8List.fromList(img.encodePng(trimmed.image)),
      width: trimmed.image.width,
      height: trimmed.image.height,
      hasInk: trimmed.hasInk,
    );
  }

  // -------------------------------------------------------------------------
  // Levels: paper -> 255, ink -> dark, anti-aliasing kept as midtones.
  // -------------------------------------------------------------------------

  /// Decodes photo bytes with any EXIF orientation baked in. Throws
  /// [FormatException] when the bytes are not a readable image.
  static img.Image _decodeUpright(Uint8List bytes) {
    final img.Image? decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const FormatException('Could not read this photo.');
    }
    if (decoded.exif.imageIfd.hasOrientation &&
        decoded.exif.imageIfd.orientation != 1) {
      return img.bakeOrientation(decoded);
    }
    return decoded;
  }

  static void _stretchToPaper(img.Image image) {
    // Paper reference: bright end of the border ring. Using a high
    // percentile instead of the mean keeps one-sided shadows from
    // dragging the background down.
    final List<int> border = <int>[];
    for (int x = 0; x < image.width; x += 2) {
      border.add(image.getPixel(x, 0).r.toInt());
      border.add(image.getPixel(x, image.height - 1).r.toInt());
    }
    for (int y = 0; y < image.height; y += 2) {
      border.add(image.getPixel(0, y).r.toInt());
      border.add(image.getPixel(image.width - 1, y).r.toInt());
    }
    border.sort();
    final int bg = border[(border.length * 0.75).floor().clamp(
      0,
      border.length - 1,
    )];

    // Ink reference: darkest 1% of the whole image (robust to dead pixels).
    final Int32List hist = Int32List(256);
    int total = 0;
    for (final img.Pixel pixel in image) {
      hist[pixel.r.toInt().clamp(0, 255)]++;
      total++;
    }
    int seen = 0;
    int lo = 0;
    for (int v = 0; v < 256; v++) {
      seen += hist[v];
      if (seen >= total * 0.01) {
        lo = v;
        break;
      }
      lo = v;
    }

    // Not enough contrast to stretch (blank / flat photo): widen the
    // range gently so sensor noise near the background cannot be mapped
    // into the ink range and survive the trim threshold.
    final int range = bg - lo;
    if (range < 25) {
      lo = bg >= 60 ? bg - 60 : 0;
    }
    final int denominator = math.max(bg - lo, 1);

    final Uint8List lut = Uint8List(256);
    for (int v = 0; v < 256; v++) {
      final int mapped = 255 - ((bg - v) * 255) ~/ denominator;
      lut[v] = mapped.clamp(0, 255);
    }

    for (final img.Pixel pixel in image) {
      final int mapped = lut[pixel.r.toInt().clamp(0, 255)];
      pixel
        ..r = mapped
        ..g = mapped
        ..b = mapped;
    }
  }

  // -------------------------------------------------------------------------
  // Margin trim: crop to the ink bounding box with a small breathing pad.
  // -------------------------------------------------------------------------

  static const int _inkThreshold = 160;
  static const int _minInkPixels = 8;

  static ({img.Image image, bool hasInk}) _trimMargins(img.Image image) {
    int minX = image.width;
    int minY = image.height;
    int maxX = -1;
    int maxY = -1;
    int inkCount = 0;

    for (int y = 0; y < image.height; y++) {
      for (int x = 0; x < image.width; x++) {
        if (image.getPixel(x, y).r < _inkThreshold) {
          inkCount++;
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }

    if (inkCount < _minInkPixels || maxX < 0) {
      return (image: image, hasInk: false);
    }

    final int pad = (0.03 * math.max(maxX - minX, maxY - minY))
        .round()
        .clamp(6, 40);
    final int left = math.max(minX - pad, 0);
    final int top = math.max(minY - pad, 0);
    final int right = math.min(maxX + pad, image.width - 1);
    final int bottom = math.min(maxY + pad, image.height - 1);

    if (left == 0 &&
        top == 0 &&
        right == image.width - 1 &&
        bottom == image.height - 1) {
      return (image: image, hasInk: true);
    }

    return (
      image: img.copyCrop(
        image,
        x: left,
        y: top,
        width: right - left + 1,
        height: bottom - top + 1,
      ),
      hasInk: true,
    );
  }
}
