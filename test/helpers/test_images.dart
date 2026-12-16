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
