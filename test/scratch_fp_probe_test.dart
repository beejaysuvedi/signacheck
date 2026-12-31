import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide ComparisonResult;
import 'package:image/image.dart' as img;
import 'package:signacheck/services/signature_comparison.dart';

import 'helpers/test_images.dart';

/// SCRATCH: hunting the reported "different signatures score ~75%" case.
void main() {
  // SCRATCH probe: prints a score table, no assertions.
  // Opt-in: flutter test --dart-define=SIGNACHECK_PROBES=true test/scratch_fp_probe_test.dart
  if (!const bool.fromEnvironment('SIGNACHECK_PROBES')) {
    test('probe thick / dense / low-res different pairs', () {},
        skip: 'opt-in probe — pass --dart-define=SIGNACHECK_PROBES=true');
    return;
  }

  test('probe thick / dense / low-res different pairs', () {
    void m(String label, Uint8List a, Uint8List b) {
      final ComparisonResult r = SignatureComparison.compare(a, b);
      // ignore: avoid_print
      print(
        '$label => ${r.similarityPercent}% verdict=${r.verdict.label} '
        'shape=${r.shapeDifferencePercent} size=${r.sizeDifferencePercent}',
      );
    }

    final Uint8List mine = File('assets/minesign.png').readAsBytesSync();

    // Thick pen: strokes occupy a large share of the box.
    m(
      'thick curve vs thick loop',
      buildSignatureCurve(thickness: 9),
      buildLoopSignature(),
    );
    m(
      'thick curve vs thick curve (different letters)',
      buildSignatureCurve(thickness: 9),
      buildSignatureCurve(thickness: 9, cycles: 3.4, phase: 2.1),
    );
    m(
      'thick real vs thick curve (portrait box)',
      mine,
      buildSignatureCurve(thickness: 9, width: 480, height: 620),
    );

    // Very low resolution (thumbnail scan).
    m(
      'low-res curve vs low-res loop',
      _down(buildSignatureCurve(), 48),
      _down(buildLoopSignature(), 48),
    );

    // Two short signatures in a big empty canvas (blank space case).
    m('short stroke A vs short stroke B (big canvas)', _tiny(1), _tiny(2));

    // Heavy blur on both sides.
    m(
      'both blurred r=4: curve vs loop',
      _blur(buildSignatureCurve(), 4),
      _blur(buildLoopSignature(), 4),
    );
    m(
      'both blurred r=4: curve vs curve(letters)',
      _blur(buildSignatureCurve(), 4),
      _blur(buildSignatureCurve(cycles: 3.4, phase: 2.1), 4),
    );

    // Signature vs a different signature stretched into the same box.
    m('mine vs loop scaled to same box', mine, _fitBox(buildLoopSignature()));
    m(
      'mine vs curve scaled to same box',
      mine,
      _fitBox(buildSignatureCurve()),
    );
  });
}

Uint8List _down(Uint8List bytes, int size) {
  final img.Image src = img.decodeImage(bytes)!;
  final int w = src.width >= src.height ? size : (size * src.width / src.height).round();
  final int h = src.width >= src.height ? (size * src.height / src.width).round() : size;
  return Uint8List.fromList(
    img.encodePng(img.copyResize(src, width: w, height: h)),
  );
}

/// A short stroke on a large mostly-empty canvas (blank space case).
Uint8List _tiny(int variant) {
  final img.Image image = img.Image(width: 600, height: 400);
  for (int y = 0; y < 400; y++) {
    for (int x = 0; x < 600; x++) {
      image.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }
  final double baseY = variant == 1 ? 190 : 210;
  for (int x = 250; x < 360; x++) {
    final double t = (x - 250) / 110;
    final int y = (baseY + (variant == 1 ? 30 : -30) * t).round();
    for (int d = -3; d <= 3; d++) {
      image.setPixelRgba(x, y + d, 25, 30, 40, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _blur(Uint8List bytes, int radius) {
  final img.Image src = img.decodeImage(bytes)!;
  final img.Image out = img.Image(
    width: src.width,
    height: src.height,
  );
  for (int y = 0; y < src.height; y++) {
    for (int x = 0; x < src.width; x++) {
      int sum = 0;
      int count = 0;
      for (int k = -radius; k <= radius; k++) {
        final int sx = x + k;
        if (sx < 0 || sx >= src.width) continue;
        sum += src.getPixel(sx, y).r.toInt();
        count++;
      }
      final int v = sum ~/ count;
      out.setPixelRgba(x, y, v, v, v, 255);
    }
  }
  final img.Image out2 = img.Image(width: out.width, height: out.height);
  for (int y = 0; y < out.height; y++) {
    for (int x = 0; x < out.width; x++) {
      int sum = 0;
      int count = 0;
      for (int k = -radius; k <= radius; k++) {
        final int sy = y + k;
        if (sy < 0 || sy >= out.height) continue;
        sum += out.getPixel(x, sy).r.toInt();
        count++;
      }
      final int v = sum ~/ count;
      out2.setPixelRgba(x, y, v, v, v, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(out2));
}

/// Stretches a signature into the same frame as the real sample.
Uint8List _fitBox(Uint8List bytes) {
  final img.Image src = img.decodeImage(bytes)!;
  return Uint8List.fromList(
    img.encodePng(img.copyResize(src, width: 864, height: 1152)),
  );
}
