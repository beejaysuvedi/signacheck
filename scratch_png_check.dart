import 'dart:typed_data';
import 'package:image/image.dart' as img;

void main() {
  final img.Image im = img.Image(width: 4, height: 4);
  for (int y = 0; y < 4; y++) {
    for (int x = 0; x < 4; x++) {
      im.setPixelRgba(x, y, 0, 0, 0, 0);
    }
  }
  im.setPixelRgba(1, 1, 25, 30, 40, 255);
  final Uint8List png = Uint8List.fromList(img.encodePng(im));
  // PNG IHDR: bytes 16..24 = width, height, bitDepth, colorType
  final int colorType = png[25];
  print('colorType=$colorType (2=RGB, 6=RGBA)');
  final img.Image? back = img.decodeImage(png);
  int minA = 255;
  for (final img.Pixel p in back!) {
    if (p.a.toInt() < minA) minA = p.a.toInt();
  }
  print('decoded minAlpha=$minA channels=${back.numChannels}');
}
