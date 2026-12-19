import 'dart:typed_data';
import 'package:image/image.dart' as img;

void main() {
  // bakeOrientation with no EXIF = no-op?
  final img.Image plain = img.Image(width: 8, height: 4);
  final img.Image baked = img.bakeOrientation(plain);
  print('plain ${plain.width}x${plain.height} -> baked ${baked.width}x${baked.height} (same=${identical(plain, baked)})');

  // bakeOrientation with orientation=6 (rotate 90 CW to display)
  final img.Image im = img.Image(width: 8, height: 4);
  im.exif.imageIfd.orientation = 6;
  final img.Image baked2 = img.bakeOrientation(im);
  print('orientation=6: ${im.width}x${im.height} -> ${baked2.width}x${baked2.height}');

  // RGBA round trip
  final img.Image rgba = img.Image(width: 4, height: 4, numChannels: 4);
  for (int y = 0; y < 4; y++) {
    for (int x = 0; x < 4; x++) {
      rgba.setPixelRgba(x, y, 0, 0, 0, 0);
    }
  }
  rgba.setPixelRgba(1, 1, 25, 30, 40, 255);
  final Uint8List png = Uint8List.fromList(img.encodePng(rgba));
  print('png colorType=${png[25]} (6=RGBA)');
  final img.Image? back = img.decodeImage(png);
  int minA = 255;
  for (final img.Pixel p in back!) {
    if (p.a.toInt() < minA) minA = p.a.toInt();
  }
  print('decoded minAlpha=$minA channels=${back.numChannels}');
}
