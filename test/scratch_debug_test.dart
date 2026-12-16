import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide ComparisonResult;
import 'package:image/image.dart' as img;
import 'package:signacheck/services/signature_comparison.dart';

import 'helpers/test_images.dart';

void main() {
  test('debug transparent vs white', () {
    final Uint8List white = buildSignatureCurve();
    final Uint8List trans = buildSignatureCurve(transparent: true);

    for (final (String label, Uint8List bytes) in [
      ('white', white),
      ('transparent', trans),
    ]) {
      final img.Image im = img.decodeImage(bytes)!;
      int minA = 255, maxA = 0, minL = 255, maxL = 0;
      int transparentPx = 0;
      int index = 0;
      final List<int> hist = List<int>.filled(256, 0);
      final List<int> lum = List<int>.filled(im.width * im.height, 0);
      for (final img.Pixel p in im) {
        final int a = p.a.toInt();
        if (a < minA) minA = a;
        if (a > maxA) maxA = a;
        if (a == 0) transparentPx++;
        final int r = ((p.r * a + 255 * (255 - a)) / 255).round();
        final int g = ((p.g * a + 255 * (255 - a)) / 255).round();
        final int b = ((p.b * a + 255 * (255 - a)) / 255).round();
        final int l = (r * 77 + g * 150 + b * 29) >> 8;
        lum[index] = l;
        hist[l]++;
        if (l < minL) minL = l;
        if (l > maxL) maxL = l;
        index++;
      }
      // Otsu
      final int total = im.width * im.height;
      int weightedSum = 0;
      for (int v = 0; v < 256; v++) {
        weightedSum += v * hist[v];
      }
      int sumB = 0, weightB = 0;
      double bestVar = -1;
      int bestT = 127;
      for (int t = 0; t < 256; t++) {
        weightB += hist[t];
        if (weightB == 0) continue;
        final int weightF = total - weightB;
        if (weightF == 0) break;
        sumB += t * hist[t];
        final double meanB = sumB / weightB;
        final double meanF = (weightedSum - sumB) / weightF;
        final double between =
            weightB.toDouble() * weightF * (meanB - meanF) * (meanB - meanF);
        if (between > bestVar) {
          bestVar = between;
          bestT = t;
        }
      }
      int ink = 0;
      int left = im.width, top = im.height, right = -1, bottom = -1;
      for (int y = 0; y < im.height; y++) {
        for (int x = 0; x < im.width; x++) {
          if (lum[y * im.width + x] <= bestT) {
            ink++;
            if (x < left) left = x;
            if (x > right) right = x;
            if (y < top) top = y;
            if (y > bottom) bottom = y;
          }
        }
      }
      // ignore: avoid_print
      print(
        '$label: ${im.width}x${im.height} alpha[$minA..$maxA] '
        'transparentPx=$transparentPx lum[$minL..$maxL] otsu=$bestT '
        'ink=$ink box=${right - left + 1}x${bottom - top + 1} '
        'coverage=${ink / ((right - left + 1) * (bottom - top + 1))}',
      );
    }

    final ComparisonResult r = SignatureComparison.compare(white, trans);
    // ignore: avoid_print
    print(
      'compare: sim=${r.similarityPercent} size=${r.sizeDifferencePercent} '
      'aspectA=${r.aspectA.toStringAsFixed(2)} aspectB=${r.aspectB.toStringAsFixed(2)}',
    );
  });
}
