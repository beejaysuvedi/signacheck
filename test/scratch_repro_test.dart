import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide ComparisonResult;
import 'package:image/image.dart' as img;
import 'package:signacheck/services/signature_comparison.dart';

import 'helpers/test_images.dart';

/// SCRATCH: measures how the engine scores variants of the *same*
/// signature to pin down why identical signatures can report ~25%.
void main() {
  void measure(String label, Uint8List a, Uint8List b) {
    try {
      final ComparisonResult r = SignatureComparison.compare(a, b);
      // ignore: avoid_print
      print(
        '$label => ${r.similarityPercent}% '
        '(shape ${(r.shapeScore * 100).toStringAsFixed(1)}, '
        'size ${r.sizeDifferencePercent}, pos ${r.positionDifferencePercent})',
      );
    } on ComparisonException catch (e) {
      // ignore: avoid_print
      print('$label => EXCEPTION ${e.code}: ${e.message}');
    }
  }

  test('repro matrix', () {
    final Uint8List base = buildSignatureCurve();

    // 1. identical
    measure('identical', base, buildSignatureCurve());

    // 2. different resolution (proportional upscale x5)
    final Uint8List big = buildSignatureCurve(
      width: 1600,
      height: 700,
      amplitude: 100,
      thickness: 15,
      margin: 150,
    );
    measure('320x140 vs 1600x700 (proportional)', base, big);

    // 3. very large photo-like resolution x10
    final Uint8List huge = buildSignatureCurve(
      width: 3200,
      height: 1400,
      amplitude: 200,
      thickness: 30,
      margin: 300,
    );
    measure('320x140 vs 3200x1400 (proportional)', base, huge);

    // 4. transparent vs white background
    measure(
      'white vs transparent bg',
      base,
      buildSignatureCurve(transparent: true),
    );

    // 5. gray "paper" background
    final Uint8List gray = _withBackground(base, 235);
    measure('white vs gray(235) paper', base, gray);

    // 6. dark-ish photo paper
    final Uint8List dim = _withBackground(base, 200);
    measure('white vs dim(200) paper', base, dim);

    // 7. shadow gradient (uneven lighting)
    final Uint8List shadow = _withShadow(base);
    measure('clean vs shadowed photo', base, shadow);

    // 8. blur (camera softness)
    final Uint8List blurred = _boxBlurImage(base, 2);
    measure('sharp vs blurred(r=2)', base, blurred);

    // 9. noise
    final Uint8List noisy = _addNoise(base, 18);
    measure('clean vs noisy(+-18)', base, noisy);

    // 10. pen thickness difference (same shape)
    measure(
      'thickness 3 vs 6',
      base,
      buildSignatureCurve(thickness: 6),
    );

    // 11. drawn (transparent) vs photo-like of the same signature
    final Uint8List photoLike = _boxBlurImage(_withShadow(base), 1);
    measure(
      'drawn transparent vs photo-like',
      buildSignatureCurve(transparent: true),
      photoLike,
    );

    // 12. resolution + background combined (the realistic cross-source case)
    measure(
      'drawn 320 vs photo 1600 dim+shadow',
      buildSignatureCurve(transparent: true),
      _withShadow(_withBackground(big, 225)),
    );

    // 13. margins differ (bbox should normalize)
    measure(
      'different margins',
      base,
      buildSignatureCurve(margin: 70),
    );

    // 14. rotated 5 deg
    measure('rotated 5deg', base, rotateImage(base, 5));

    // 15. resolution x4 AND rotated 4 deg
    measure(
      'big + rotated 4deg',
      base,
      rotateImage(big, 4),
    );
  });
}

// ---------------------------------------------------------------------------
// Variant builders
// ---------------------------------------------------------------------------

Uint8List _withBackground(Uint8List bytes, int level) {
  final img.Image src = img.decodeImage(bytes)!;
  final img.Image out = img.Image(width: src.width, height: src.height);
  for (int y = 0; y < src.height; y++) {
    for (int x = 0; x < src.width; x++) {
      final img.Pixel p = src.getPixel(x, y);
      final int lum = (p.r.toInt() * 77 + p.g.toInt() * 150 + p.b.toInt() * 29) >> 8;
      final int v = ((lum / 255) * level).round().clamp(0, 255);
      out.setPixelRgba(x, y, v, v, v, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(out));
}

Uint8List _withShadow(Uint8List bytes) {
  final img.Image src = img.decodeImage(bytes)!;
  final img.Image out = img.Image(width: src.width, height: src.height);
  for (int y = 0; y < src.height; y++) {
    for (int x = 0; x < src.width; x++) {
      final img.Pixel p = src.getPixel(x, y);
      final int lum = (p.r.toInt() * 77 + p.g.toInt() * 150 + p.b.toInt() * 29) >> 8;
      // Linear falloff: bright bottom-right, dark top-left.
      final double gx = x / src.width;
      final double gy = y / src.height;
      final double light = 0.55 + 0.45 * ((gx + gy) / 2);
      final int v = (lum * light).round().clamp(0, 255);
      out.setPixelRgba(x, y, v, v, v, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(out));
}

Uint8List _boxBlurImage(Uint8List bytes, int radius) {
  final img.Image src = img.decodeImage(bytes)!;
  final int w = src.width;
  final int h = src.height;
  final List<int> lum = List<int>.filled(w * h, 0);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final img.Pixel p = src.getPixel(x, y);
      lum[y * w + x] = (p.r.toInt() * 77 + p.g.toInt() * 150 + p.b.toInt() * 29) >> 8;
    }
  }
  final img.Image out = img.Image(width: w, height: h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      int sum = 0;
      int count = 0;
      for (int k = -radius; k <= radius; k++) {
        final int sx = x + k;
        if (sx < 0 || sx >= w) continue;
        sum += lum[y * w + sx];
        count++;
      }
      int v = sum ~/ count;
      // Second pass (vertical) approximated by re-reading — do it properly:
      // store horizontal first.
      out.setPixelRgba(x, y, v, v, v, 255);
    }
  }
  // Vertical pass.
  final List<int> horiz = List<int>.filled(w * h, 0);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final img.Pixel p = out.getPixel(x, y);
      horiz[y * w + x] = p.r.toInt();
    }
  }
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      int sum = 0;
      int count = 0;
      for (int k = -radius; k <= radius; k++) {
        final int sy = y + k;
        if (sy < 0 || sy >= h) continue;
        sum += horiz[sy * w + x];
        count++;
      }
      final int v = sum ~/ count;
      out.setPixelRgba(x, y, v, v, v, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(out));
}

Uint8List _addNoise(Uint8List bytes, int amplitude) {
  final img.Image src = img.decodeImage(bytes)!;
  final img.Image out = img.Image(width: src.width, height: src.height);
  final math.Random rng = math.Random(7);
  for (int y = 0; y < src.height; y++) {
    for (int x = 0; x < src.width; x++) {
      final img.Pixel p = src.getPixel(x, y);
      final int delta = rng.nextInt(amplitude * 2 + 1) - amplitude;
      final int v = (p.r.toInt() + delta).clamp(0, 255);
      out.setPixelRgba(x, y, v, v, v, p.a.toInt());
    }
  }
  return Uint8List.fromList(img.encodePng(out));
}
