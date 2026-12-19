import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'test_images.dart';

/// One labelled comparison pair used to calibrate and verify the engine.
class LabelledPair {
  const LabelledPair({
    required this.id,
    required this.description,
    required this.genuine,
    required this.bytesA,
    required this.bytesB,
  });

  /// Stable id (`G01`, `D01`, ...) so before/after tables line up.
  final String id;

  /// What the pair represents.
  final String description;

  /// True = same signature, false = clearly different signatures.
  final bool genuine;

  final Uint8List bytesA;
  final Uint8List bytesB;
}

/// The real sample signature shipped with the app — the "genuine"
/// reference for every pair that does not need a synthetic writer.
Uint8List loadMineSign() => File('assets/minesign.png').readAsBytesSync();

// ---------------------------------------------------------------------------
// Degradations (all deterministic)
// ---------------------------------------------------------------------------

/// Aspect-preserving resize — a "scan at another resolution".
Uint8List scaleImage(Uint8List bytes, double factor) {
  final img.Image src = img.decodeImage(bytes)!;
  final img.Image out = img.copyResize(
    src,
    width: math.max(1, (src.width * factor).round()),
    height: math.max(1, (src.height * factor).round()),
    interpolation: img.Interpolation.linear,
  );
  return Uint8List.fromList(img.encodePng(out));
}

/// Separable box blur — camera softness / out-of-focus scan.
Uint8List blurImage(Uint8List bytes, int radius) {
  final img.Image src = img.decodeImage(bytes)!;
  final int w = src.width;
  final int h = src.height;
  final List<int> lum = _luminance(src);

  final List<int> horizontal = List<int>.filled(w * h, 0);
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
      horizontal[y * w + x] = sum ~/ count;
    }
  }

  final img.Image out = img.Image(width: w, height: h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      int sum = 0;
      int count = 0;
      for (int k = -radius; k <= radius; k++) {
        final int sy = y + k;
        if (sy < 0 || sy >= h) continue;
        sum += horizontal[sy * w + x];
        count++;
      }
      final int v = sum ~/ count;
      out.setPixelRgba(x, y, v, v, v, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(out));
}

/// Additive uniform noise with a fixed seed (scanner sensor noise).
Uint8List addNoise(Uint8List bytes, int amplitude, {int seed = 7}) {
  final img.Image src = img.decodeImage(bytes)!;
  final img.Image out = img.Image(
    width: src.width,
    height: src.height,
    numChannels: 4,
  );
  final math.Random rng = math.Random(seed);
  for (int y = 0; y < src.height; y++) {
    for (int x = 0; x < src.width; x++) {
      final img.Pixel p = src.getPixel(x, y);
      final int delta = rng.nextInt(amplitude * 2 + 1) - amplitude;
      out.setPixelRgba(
        x,
        y,
        (p.r.toInt() + delta).clamp(0, 255),
        (p.g.toInt() + delta).clamp(0, 255),
        (p.b.toInt() + delta).clamp(0, 255),
        p.a.toInt(),
      );
    }
  }
  return Uint8List.fromList(img.encodePng(out));
}

/// Re-encode as JPEG (what a photo upload does).
Uint8List jpegEncode(Uint8List bytes, {int quality = 70}) {
  final img.Image src = img.decodeImage(bytes)!;
  return Uint8List.fromList(img.encodeJpg(src, quality: quality));
}

/// Flatten onto a solid background of [level] (0 = black, 255 = white).
Uint8List withBackground(Uint8List bytes, int level) {
  final img.Image src = img.decodeImage(bytes)!;
  final img.Image out = img.Image(
    width: src.width,
    height: src.height,
    numChannels: 4,
  );
  for (int y = 0; y < src.height; y++) {
    for (int x = 0; x < src.width; x++) {
      final img.Pixel p = src.getPixel(x, y);
      final int a = p.a.toInt();
      final int r = ((p.r.toInt() * a + level * (255 - a)) / 255).round();
      out.setPixelRgba(x, y, r, r, r, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(out));
}

/// Invert: white ink on a dark surface (polarity flip case).
Uint8List invertInk(Uint8List bytes) {
  final img.Image src = img.decodeImage(bytes)!;
  final img.Image out = img.Image(
    width: src.width,
    height: src.height,
    numChannels: 4,
  );
  for (int y = 0; y < src.height; y++) {
    for (int x = 0; x < src.width; x++) {
      final img.Pixel p = src.getPixel(x, y);
      final int a = p.a.toInt();
      final int r = ((p.r.toInt() * a + 255 * (255 - a)) / 255).round();
      out.setPixelRgba(x, y, 255 - r, 255 - r, 255 - r, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(out));
}

/// Low-frequency elastic warp: a different-but-same-writer capture
/// (handwriting never comes out identical twice).
Uint8List naturalVariation(Uint8List bytes, {double amplitude = 3.0}) {
  final img.Image src = img.decodeImage(bytes)!;
  final int w = src.width;
  final int h = src.height;
  final img.Image out = img.Image(width: w, height: h, numChannels: 4);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final double dx =
          math.sin(y / (h / 2.0) * math.pi) * amplitude +
          math.sin(x / (w / 3.0) * math.pi * 0.5) * (amplitude * 0.4);
      final double dy =
          math.cos(x / (w / 2.0) * math.pi) * amplitude * 0.6 +
          math.sin(y / (h / 4.0) * math.pi * 0.7) * (amplitude * 0.3);
      final int sx = (x + dx).round().clamp(0, w - 1);
      final int sy = (y + dy).round().clamp(0, h - 1);
      final img.Pixel p = src.getPixel(sx, sy);
      out.setPixelRgba(
        x,
        y,
        p.r.toInt(),
        p.g.toInt(),
        p.b.toInt(),
        p.a.toInt(),
      );
    }
  }
  return Uint8List.fromList(img.encodePng(out));
}

List<int> _luminance(img.Image image) {
  final List<int> lum = List<int>.filled(image.width * image.height, 0);
  int i = 0;
  for (final img.Pixel p in image) {
    lum[i++] =
        (p.r.toInt() * 77 + p.g.toInt() * 150 + p.b.toInt() * 29) >> 8;
  }
  return lum;
}

// ---------------------------------------------------------------------------
// The labelled set
// ---------------------------------------------------------------------------

/// Genuine pairs (same signature, different capture) and different pairs
/// (clearly different signatures). Ordered so the before/after tables are
/// directly comparable.
List<LabelledPair> buildLabelledTestSet(Uint8List mineSign) {
  final Uint8List real = mineSign;
  // Two synthetic writers: `curve` (wavy) and `loop` (circle + dash).
  final Uint8List writerA = buildSignatureCurve();
  final Uint8List writerB = buildLoopSignature();

  final List<LabelledPair> pairs = <LabelledPair>[
    // --- genuine: real signature, benign capture differences ---------
    LabelledPair(
      id: 'G01',
      description: 'identical (real sample)',
      genuine: true,
      bytesA: real,
      bytesB: real,
    ),
    LabelledPair(
      id: 'G02',
      description: 'scaled 0.5x',
      genuine: true,
      bytesA: real,
      bytesB: scaleImage(real, 0.5),
    ),
    LabelledPair(
      id: 'G03',
      description: 'scaled 2x',
      genuine: true,
      bytesA: real,
      bytesB: scaleImage(real, 2.0),
    ),
    LabelledPair(
      id: 'G04',
      description: 'rotated 5 deg',
      genuine: true,
      bytesA: real,
      bytesB: rotateImage(real, 5),
    ),
    LabelledPair(
      id: 'G05',
      description: 'rotated -7 deg',
      genuine: true,
      bytesA: real,
      bytesB: rotateImage(real, -7),
    ),
    LabelledPair(
      id: 'G06',
      description: 'blurred r=2',
      genuine: true,
      bytesA: real,
      bytesB: blurImage(real, 2),
    ),
    LabelledPair(
      id: 'G07',
      description: 'noisy +-18',
      genuine: true,
      bytesA: real,
      bytesB: addNoise(real, 18),
    ),
    LabelledPair(
      id: 'G08',
      description: 'jpeg q70',
      genuine: true,
      bytesA: real,
      bytesB: jpegEncode(real, quality: 70),
    ),
    LabelledPair(
      id: 'G09',
      description: 'transparent vs white bg (drawn)',
      genuine: true,
      bytesA: buildSignatureCurve(transparent: true),
      bytesB: buildSignatureCurve(),
    ),
    LabelledPair(
      id: 'G10',
      description: 'white vs dark bg (polarity flip)',
      genuine: true,
      bytesA: buildSignatureCurve(),
      bytesB: invertInk(buildSignatureCurve()),
    ),
    LabelledPair(
      id: 'G11',
      description: 'natural variation (same writer)',
      genuine: true,
      bytesA: writerA,
      bytesB: naturalVariation(buildSignatureCurve(phase: 0.35), amplitude: 3),
    ),
    LabelledPair(
      id: 'G12',
      description: 'degraded scan of same signature',
      genuine: true,
      bytesA: real,
      bytesB: jpegEncode(
        addNoise(blurImage(rotateImage(real, 3), 2), 12),
        quality: 55,
      ),
    ),
    LabelledPair(
      id: 'G13',
      description: 'drawn vs photo-like capture',
      genuine: true,
      bytesA: buildSignatureCurve(transparent: true),
      bytesB: blurImage(withBackground(buildSignatureCurve(), 228), 1),
    ),
    LabelledPair(
      id: 'G14',
      description: 'pen thickness 3 vs 6 (same shape)',
      genuine: true,
      bytesA: buildSignatureCurve(thickness: 3),
      bytesB: buildSignatureCurve(thickness: 6),
    ),

    // --- different signatures ----------------------------------------
    LabelledPair(
      id: 'D01',
      description: 'real sample vs loop signature',
      genuine: false,
      bytesA: real,
      bytesB: writerB,
    ),
    LabelledPair(
      id: 'D02',
      description: 'real sample vs mirrored real sample',
      genuine: false,
      bytesA: real,
      bytesB: _mirror(real),
    ),
    LabelledPair(
      id: 'D03',
      description: 'curve writer vs loop writer',
      genuine: false,
      bytesA: writerA,
      bytesB: writerB,
    ),
    LabelledPair(
      id: 'D04',
      description: 'different proportions (wide vs tall)',
      genuine: false,
      bytesA: buildSignatureCurve(width: 320, height: 140, amplitude: 20),
      bytesB: buildSignatureCurve(
        width: 200,
        height: 240,
        amplitude: 60,
        cycles: 3.5,
        margin: 20,
      ),
    ),
    LabelledPair(
      id: 'D05',
      description: 'curve vs curve, different letters (2.6 cyc)',
      genuine: false,
      bytesA: buildSignatureCurve(),
      bytesB: buildSignatureCurve(cycles: 2.6, phase: 1.9, amplitude: 26),
    ),
    LabelledPair(
      id: 'D06',
      description: 'real sample vs synthetic curve',
      genuine: false,
      bytesA: real,
      bytesB: writerA,
    ),
    LabelledPair(
      id: 'D07',
      description: 'loop vs mirrored loop',
      genuine: false,
      bytesA: writerB,
      bytesB: _mirror(writerB),
    ),
    LabelledPair(
      id: 'D08',
      description: 'different loop position + size',
      genuine: false,
      bytesA: buildLoopSignature(),
      bytesB: buildLoopSignature(width: 480, height: 180),
    ),
    LabelledPair(
      id: 'D09',
      description: 'zigzag writer vs sine writer (same box)',
      genuine: false,
      bytesA: _buildZigzagSignature(),
      bytesB: buildSignatureCurve(),
    ),
    LabelledPair(
      id: 'D10',
      description: 'sine writer vs sine writer, other cadence',
      genuine: false,
      bytesA: buildSignatureCurve(cycles: 1.5, amplitude: 20),
      bytesB: buildSignatureCurve(cycles: 4.5, amplitude: 20, thickness: 2),
    ),
    // Worst false positives found while probing the baseline engine:
    // thick pen + similar ink envelope inflates the blurred-cosine term.
    LabelledPair(
      id: 'D11',
      description: 'thick pen, different letters (worst baseline FP)',
      genuine: false,
      bytesA: buildSignatureCurve(thickness: 14),
      bytesB: buildSignatureCurve(
        thickness: 14,
        cycles: 2.6,
        phase: 1.9,
        amplitude: 26,
      ),
    ),
    LabelledPair(
      id: 'D12',
      description: 'thick pen, sine vs zigzag',
      genuine: false,
      bytesA: buildSignatureCurve(thickness: 12),
      bytesB: _buildZigzagSignature(thickness: 12),
    ),
  ];
  return pairs;
}

/// A third synthetic writer: sharp zig-zag strokes (angular printing)
/// inside the same frame proportions as [buildSignatureCurve].
Uint8List _buildZigzagSignature({
  int width = 320,
  int height = 140,
  int thickness = 3,
}) {
  final img.Image image = img.Image(width: width, height: height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      image.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }
  const double margin = 30;
  final double usable = width - 2 * margin;
  final double midY = height / 2;
  const int segments = 7;
  for (int s = 0; s < segments; s++) {
    final double x0 = margin + usable * s / segments;
    final double x1 = margin + usable * (s + 1) / segments;
    final double y0 = s.isEven ? midY - 28 : midY + 28;
    final double y1 = s.isEven ? midY + 24 : midY - 24;
    final int steps = 40;
    for (int i = 0; i <= steps; i++) {
      final double t = i / steps;
      final int x = (x0 + (x1 - x0) * t).round();
      final int y = (y0 + (y1 - y0) * t).round();
      for (int d = -thickness; d <= thickness; d++) {
        final int yy = y + d;
        if (x >= 0 && x < width && yy >= 0 && yy < height) {
          image.setPixelRgba(x, yy, 25, 30, 40, 255);
        }
      }
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _mirror(Uint8List bytes) {
  final img.Image src = img.decodeImage(bytes)!;
  return Uint8List.fromList(
    img.encodePng(img.copyFlip(src, direction: img.FlipDirection.horizontal)),
  );
}
