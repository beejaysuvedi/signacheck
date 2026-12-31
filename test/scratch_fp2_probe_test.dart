import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide ComparisonResult;
import 'package:image/image.dart' as img;
import 'package:signacheck/services/signature_comparison.dart';

import 'helpers/labelled_test_set.dart';
import 'helpers/test_images.dart';

/// SCRATCH: deliberate "similar envelope, different structure" pairs —
/// the configuration the reported ~75% false positive should come from.
void main() {
  // SCRATCH probe: prints a score table, no assertions.
  // Opt-in: flutter test --dart-define=SIGNACHECK_PROBES=true test/scratch_fp2_probe_test.dart
  if (!const bool.fromEnvironment('SIGNACHECK_PROBES')) {
    test('probe high false-positive configs', () {},
        skip: 'opt-in probe — pass --dart-define=SIGNACHECK_PROBES=true');
    return;
  }

  test('probe high false-positive configs', () {
    void m(String label, Uint8List a, Uint8List b) {
      final ComparisonResult r = SignatureComparison.compare(a, b);
      // ignore: avoid_print
      print(
        '$label => ${r.similarityPercent}% verdict=${r.verdict.label} '
        'shape=${r.shapeDifferencePercent}',
      );
    }

    m('thick M vs thick W (same box)', _letter('M'), _letter('W'));
    m('thick M vs thick N (same box)', _letter('M'), _letter('N'));
    m('thick curve vs thick zigzag', _zig(12), buildSignatureCurve(thickness: 12));
    m(
      'thick curve vs thick loop',
      buildSignatureCurve(thickness: 14),
      buildLoopSignature(),
    );
    m(
      'thick curve vs thick curve (letters)',
      buildSignatureCurve(thickness: 14),
      buildSignatureCurve(thickness: 14, cycles: 2.6, phase: 1.9, amplitude: 26),
    );
    m('cursive-like A vs B (thick)', _cursive(1), _cursive(2));
    m('cursive-like A vs C (thick)', _cursive(1), _cursive(3));
    m('mine vs cursive-like A (thick)', loadMineSign(), _cursive(1));
  });
}

/// A big single letter drawn with a thick pen in a fixed box.
Uint8List _letter(String which) {
  const int w = 400;
  const int h = 300;
  final img.Image image = img.Image(width: w, height: h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      image.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }
  void stamp(double x, double y) {
    for (int dx = -9; dx <= 9; dx++) {
      for (int dy = -9; dy <= 9; dy++) {
        final int px = (x + dx).round();
        final int py = (y + dy).round();
        if (px >= 0 && px < w && py >= 0 && py < h) {
          image.setPixelRgba(px, py, 25, 30, 40, 255);
        }
      }
    }
  }

  void line(double x0, double y0, double x1, double y1) {
    const int steps = 200;
    for (int i = 0; i <= steps; i++) {
      final double t = i / steps;
      stamp(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t);
    }
  }

  switch (which) {
    case 'M':
      line(60, 250, 60, 60);
      line(60, 60, 200, 200);
      line(200, 200, 340, 60);
      line(340, 60, 340, 250);
    case 'W':
      line(50, 60, 120, 250);
      line(120, 250, 200, 110);
      line(200, 110, 280, 250);
      line(280, 250, 350, 60);
    default:
      line(60, 250, 60, 60);
      line(60, 60, 340, 60);
      line(200, 60, 200, 250);
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _zig(int thickness) {
  const int w = 320;
  const int h = 140;
  final img.Image image = img.Image(width: w, height: h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      image.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }
  const segments = 7;
  for (int s = 0; s < segments; s++) {
    final double x0 = 30 + (260) * s / segments;
    final double x1 = 30 + (260) * (s + 1) / segments;
    final double y0 = s.isEven ? 42 : 98;
    final double y1 = s.isEven ? 94 : 46;
    for (int i = 0; i <= 60; i++) {
      final double t = i / 60;
      final int x = (x0 + (x1 - x0) * t).round();
      final int y = (y0 + (y1 - y0) * t).round();
      for (int d = -thickness; d <= thickness; d++) {
        final int yy = y + d;
        if (x >= 0 && x < w && yy >= 0 && yy < h) {
          image.setPixelRgba(x, yy, 25, 30, 40, 255);
        }
      }
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

/// Cursive-ish signature: loops + long underline flourish, thick pen.
Uint8List _cursive(int variant) {
  const int w = 500;
  const int h = 260;
  final img.Image image = img.Image(width: w, height: h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      image.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }
  void stamp(double x, double y, int r) {
    for (int dx = -r; dx <= r; dx++) {
      for (int dy = -r; dy <= r; dy++) {
        final int px = (x + dx).round();
        final int py = (y + dy).round();
        if (px >= 0 && px < w && py >= 0 && py < h) {
          image.setPixelRgba(px, py, 25, 30, 40, 255);
        }
      }
    }
  }

  // Main body: a few loops whose geometry differs per variant.
  final List<List<double>> bodies = <List<double>>[
    <double>[0.08, 0.60, 0.16, 0.24, 0.30, 0.55, 0.22, 0.72, 0.34, 0.34, 0.52, 0.62, 0.66, 0.28, 0.82, 0.58, 0.92, 0.34],
    <double>[0.10, 0.36, 0.22, 0.68, 0.34, 0.30, 0.46, 0.64, 0.58, 0.34, 0.70, 0.66, 0.84, 0.40, 0.92, 0.62],
    <double>[0.06, 0.72, 0.14, 0.34, 0.26, 0.64, 0.38, 0.26, 0.50, 0.58, 0.62, 0.74, 0.72, 0.32, 0.88, 0.56],
  ];
  final List<double> body = bodies[variant - 1];
  for (int i = 0; i + 3 < body.length; i += 2) {
    final double x0 = body[i] * w;
    final double y0 = body[i + 1] * h;
    final double x1 = body[i + 2] * w;
    final double y1 = body[i + 3] * h;
    const int steps = 120;
    for (int s = 0; s <= steps; s++) {
      final double t = s / steps;
      final double bulge = (variant.isEven ? 1 : -1) * 40 * (t - 0.5) * (t - 0.5) * 4;
      stamp(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t + bulge, 6);
    }
  }

  // Underline flourish.
  final double uy = variant == 1 ? 0.84 : (variant == 2 ? 0.80 : 0.88);
  for (double t = 0; t <= 1; t += 0.004) {
    stamp(
      w * (0.08 + 0.84 * t),
      h * (uy + 0.08 - 0.18 * t),
      4,
    );
  }
  return Uint8List.fromList(img.encodePng(image));
}
