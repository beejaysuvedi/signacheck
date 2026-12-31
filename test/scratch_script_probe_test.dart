import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide ComparisonResult;
import 'package:image/image.dart' as img;
import 'package:signacheck/services/signature_comparison.dart';

/// SCRATCH: probes how the current engine scores realistic-looking but
/// clearly different signatures (to reproduce the reported ~75% false
/// positive) before fixtures are added to the labelled set.
void main() {
  // SCRATCH probe: prints a score table, no assertions.
  // Opt-in: flutter test --dart-define=SIGNACHECK_PROBES=true test/scratch_script_probe_test.dart
  if (!const bool.fromEnvironment('SIGNACHECK_PROBES')) {
    test('probe realistic different signatures', () {},
        skip: 'opt-in probe — pass --dart-define=SIGNACHECK_PROBES=true');
    return;
  }

  test('probe realistic different signatures', () {
    void m(String label, Uint8List a, Uint8List b) {
      final ComparisonResult r = SignatureComparison.compare(a, b);
      // ignore: avoid_print
      print(
        '$label => ${r.similarityPercent}% verdict=${r.verdict.label} '
        'shape=${r.shapeDifferencePercent} size=${r.sizeDifferencePercent}',
      );
    }

    final Uint8List mine = _readMine();
    final Uint8List s1 = script(points: _setA, underlineY: 0.82);
    final Uint8List s2 = script(points: _setB, underlineY: 0.86);
    final Uint8List s3 = script(points: _setC, underlineY: 0.78);

    m('script A vs script B (same style/size)', s1, s2);
    m('script A vs script C', s1, s3);
    m('script B vs script C', s2, s3);
    m('minesign vs script A', mine, s1);
    m('minesign vs script B', mine, s2);
    m('minesign vs script C', mine, s3);
    m('minesign vs script A (resized)', mine, _scale(s1, 0.6));
  });
}

Uint8List _readMine() => File('assets/minesign.png').readAsBytesSync();

// --- script signature generator ------------------------------------------

List<(double, double)> _setA = <(double, double)>[
  (0.08, 0.62),
  (0.14, 0.30),
  (0.26, 0.24),
  (0.30, 0.55),
  (0.24, 0.72),
  (0.16, 0.66),
  (0.22, 0.44),
  (0.34, 0.40),
  (0.44, 0.60),
  (0.52, 0.36),
  (0.60, 0.58),
  (0.70, 0.34),
  (0.80, 0.56),
  (0.90, 0.30),
];

List<(double, double)> _setB = <(double, double)>[
  (0.10, 0.40),
  (0.20, 0.66),
  (0.30, 0.36),
  (0.40, 0.64),
  (0.46, 0.40),
  (0.54, 0.66),
  (0.62, 0.34),
  (0.68, 0.58),
  (0.78, 0.44),
  (0.88, 0.62),
];

List<(double, double)> _setC = <(double, double)>[
  (0.06, 0.70),
  (0.18, 0.36),
  (0.28, 0.62),
  (0.36, 0.28),
  (0.48, 0.52),
  (0.58, 0.72),
  (0.66, 0.38),
  (0.76, 0.66),
  (0.86, 0.42),
  (0.94, 0.60),
];

Uint8List script({
  required List<(double, double)> points,
  required double underlineY,
  int width = 420,
  int height = 200,
}) {
  final img.Image image = img.Image(width: width, height: height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      image.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }

  // Catmull-Rom through the control points.
  final List<(double, double)> pts = <(double, double)>[
    points.first,
    ...points,
    points.last,
  ];
  for (int i = 1; i < pts.length - 2; i++) {
    final (double x0, double y0) = pts[i - 1];
    final (double x1, double y1) = pts[i];
    final (double x2, double y2) = pts[i + 1];
    final (double x3, double y3) = pts[i + 2];
    for (double t = 0; t <= 1; t += 0.02) {
      final double t2 = t * t;
      final double t3 = t2 * t;
      final double x = 0.5 *
          ((2 * x1) +
              (-x0 + x2) * t +
              (2 * x0 - 5 * x1 + 4 * x2 - x3) * t2 +
              (-x0 + 3 * x1 - 3 * x2 + x3) * t3);
      final double y = 0.5 *
          ((2 * y1) +
              (-y0 + y2) * t +
              (2 * y0 - 5 * y1 + 4 * y2 - y3) * t2 +
              (-y0 + 3 * y1 - 3 * y2 + y3) * t3);
      final int px = (x * width).round();
      final int py = (y * height).round();
      for (int d = -3; d <= 3; d++) {
        final int xx = px + d;
        if (xx >= 0 && xx < width && py >= 0 && py < height) {
          image.setPixelRgba(xx, py, 25, 30, 40, 255);
        }
      }
    }
  }

  // Long diagonal underline flourish (like the sample signature).
  final int uy = (height * underlineY).round();
  for (double t = 0; t <= 1; t += 0.005) {
    final int x = (width * (0.10 + 0.80 * t)).round();
    final int y = (uy + (0.10 - 0.22 * t) * height).round();
    for (int d = -2; d <= 2; d++) {
      final int xx = x + d;
      if (xx >= 0 && xx < width && y >= 0 && y < height) {
        image.setPixelRgba(xx, y, 25, 30, 40, 255);
      }
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _scale(Uint8List bytes, double f) {
  final img.Image src = img.decodeImage(bytes)!;
  return Uint8List.fromList(
    img.encodePng(
      img.copyResize(
        src,
        width: (src.width * f).round(),
        height: (src.height * f).round(),
      ),
    ),
  );
}
