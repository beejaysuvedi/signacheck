import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// White photo with a soft gray shadow in one corner and a dark wavy
/// stroke across the middle — what a signature on unevenly lit paper
/// looks like after the camera captures it.
Uint8List buildStrokePhoto({int width = 320, int height = 200}) {
  final img.Image image = img.Image(width: width, height: height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      image.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }

  // Uneven lighting: gray shadow over the top-left corner.
  for (int y = 0; y < height ~/ 4; y++) {
    for (int x = 0; x < width ~/ 5; x++) {
      image.setPixelRgba(x, y, 214, 214, 214, 255);
    }
  }

  // Wavy stroke across the middle (the "signature").
  for (int x = 40; x < width - 40; x++) {
    final int centerY = height ~/ 2 + (math.sin(x / 14) * 12).round();
    for (int t = -3; t <= 3; t++) {
      image.setPixelRgba(x, centerY + t, 25, 30, 40, 255);
    }
  }

  return Uint8List.fromList(img.encodePng(image));
}

/// White photo carrying a dark stroke across the middle (the signature,
/// which sits *inside* the scan guide) plus a dark marker block in each
/// corner (well *outside* it).
///
/// Cropping to the guide must keep the stroke and lose every marker —
/// that is what "only the framed area was saved" means in pixels.
Uint8List buildMarkedPhoto({int width = 640, int height = 480}) {
  final img.Image image = img.Image(width: width, height: height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      image.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }

  // Signature stroke through the middle.
  for (int x = width ~/ 4; x < width - width ~/ 4; x++) {
    final int centerY = height ~/ 2 + (math.sin(x / 14) * 12).round();
    for (int t = -3; t <= 3; t++) {
      image.setPixelRgba(x, centerY + t, 25, 30, 40, 255);
    }
  }

  // Corner markers: small blocks, well outside a centred guide on every
  // preview shape the tests use (the guide never starts before ~7% of the
  // width, markers stop at 5%).
  final int size = math.max(8, math.min(width, height) ~/ 20);
  const List<(int, int)> corners = <(int, int)>[
    (0, 0),
    (1, 0),
    (0, 1),
    (1, 1),
  ];
  for (final (int cx, int cy) in corners) {
    final int x0 = cx == 0 ? 0 : width - size;
    final int y0 = cy == 0 ? 0 : height - size;
    for (int y = y0; y < y0 + size; y++) {
      for (int x = x0; x < x0 + size; x++) {
        image.setPixelRgba(x, y, 25, 30, 40, 255);
      }
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

/// All-white photo with nothing to scan.
Uint8List buildBlankPhoto({int width = 160, int height = 120}) {
  final img.Image image = img.Image(width: width, height: height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      image.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

// ---------------------------------------------------------------------------
// Signature-curve fixtures for the comparison engine
// ---------------------------------------------------------------------------

void _fillBackground(img.Image image, {required bool transparent}) {
  final int r = transparent ? 0 : 255;
  final int a = transparent ? 0 : 255;
  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      image.setPixelRgba(x, y, r, r, r, a);
    }
  }
}

/// A signature-like sine stroke with tapered ends, drawn dark on white
/// (or dark on transparent when [transparent] is true — like the draw
/// screen's PNG output).
///
/// Variants used by the comparison tests:
///  * identical: same arguments twice
///  * similar: slightly different [amplitude] / [phase]
///  * shifted: [shiftX] moves the whole stroke inside the frame
///  * mirrored: [mirrored] flips it horizontally (a "different" signature)
///  * different proportions: different [width]/[height]/[amplitude]
Uint8List buildSignatureCurve({
  int width = 320,
  int height = 140,
  double amplitude = 20,
  double phase = 0,
  double cycles = 1.5,
  int thickness = 3,
  double margin = 30,
  double shiftX = 0,
  bool mirrored = false,
  bool transparent = false,
}) {
  // Four channels are mandatory: `img.Image()` defaults to RGB and would
  // silently drop the alpha channel, turning a transparent background
  // into opaque black.
  final img.Image image = img.Image(
    width: width,
    height: height,
    numChannels: 4,
  );
  _fillBackground(image, transparent: transparent);

  final double midY = height / 2;
  final double usable = width - 2 * margin;
  final int ink = transparent ? 255 : 255;
  final int rgb = 25;

  for (int i = 0; i <= usable; i++) {
    final double t = i / usable;
    final double x = margin + shiftX + i;
    final double env = 0.35 + 0.65 * math.sin(t * math.pi);
    final double y = midY +
        math.sin(t * math.pi * 2 * cycles + phase) * amplitude * env;
    final double px = mirrored ? width - x : x;
    final int xi = px.round();
    if (xi < 0 || xi >= width) continue;
    for (int d = -thickness; d <= thickness; d++) {
      final int yy = (y + d).round();
      if (yy >= 0 && yy < height) {
        image.setPixelRgba(xi, yy, rgb, rgb + 5, rgb + 15, ink);
      }
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

/// A completely different signature shape: a loop (circle) plus a dash —
/// used as the "different signature" counterpart to [buildSignatureCurve].
Uint8List buildLoopSignature({
  int width = 320,
  int height = 140,
  bool transparent = false,
}) {
  final img.Image image = img.Image(
    width: width,
    height: height,
    numChannels: 4,
  );
  _fillBackground(image, transparent: transparent);

  final double cx = width * 0.35;
  final double cy = height * 0.42;
  final double radius = math.min(width, height) * 0.24;

  for (double a = 0; a < math.pi * 2; a += 0.01) {
    final int x = (cx + math.cos(a) * radius).round();
    final int y = (cy + math.sin(a) * radius * 0.8).round();
    for (int d = -2; d <= 2; d++) {
      final int xx = x + d;
      if (xx >= 0 && xx < width && y >= 0 && y < height) {
        image.setPixelRgba(xx, y, 25, 30, 40, 255);
      }
    }
  }

  // The dash under the loop.
  final int dashY = (height * 0.78).round();
  for (int x = (width * 0.55).round(); x < (width * 0.88).round(); x++) {
    for (int d = -2; d <= 2; d++) {
      final int y = dashY + d;
      if (y >= 0 && y < height) {
        image.setPixelRgba(x, y, 25, 30, 40, 255);
      }
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

/// Rotates an encoded image by [degrees] onto a white background (what an
/// image editor produces when a photo is tilted). Used to simulate a
/// slightly-misaligned signature capture for the rotation search tests.
Uint8List rotateImage(Uint8List bytes, double degrees) {
  final img.Image src = img.decodeImage(bytes)!;
  final double radians = degrees * math.pi / 180;
  final double ca = math.cos(radians);
  final double sa = math.sin(radians);
  final int w = src.width;
  final int h = src.height;
  final int outW = (w * ca.abs() + h * sa.abs()).ceil();
  final int outH = (w * sa.abs() + h * ca.abs()).ceil();

  final img.Image out = img.Image(width: outW, height: outH);
  for (int y = 0; y < outH; y++) {
    for (int x = 0; x < outW; x++) {
      // Inverse-map the destination pixel into the source image.
      final double dx = x + 0.5 - outW / 2;
      final double dy = y + 0.5 - outH / 2;
      final double sx = ca * dx + sa * dy + w / 2;
      final double sy = -sa * dx + ca * dy + h / 2;
      final int ix = sx.floor();
      final int iy = sy.floor();
      if (ix >= 0 && ix < w && iy >= 0 && iy < h) {
        // Composite over white: a transparent source must not become
        // opaque black in the rotated copy.
        final img.Pixel p = src.getPixel(ix, iy);
        final int a = p.a.toInt();
        final int r = ((p.r.toInt() * a + 255 * (255 - a)) / 255).round();
        final int g = ((p.g.toInt() * a + 255 * (255 - a)) / 255).round();
        final int b = ((p.b.toInt() * a + 255 * (255 - a)) / 255).round();
        out.setPixelRgba(x, y, r, g, b, 255);
      } else {
        out.setPixelRgba(x, y, 255, 255, 255, 255);
      }
    }
  }
  return Uint8List.fromList(img.encodePng(out));
}
