import 'package:image/image.dart' as img;

void main() {
  final img.Image im = img.Image(width: 2, height: 2);
  print('default numChannels=${im.numChannels} format=${im.format}');
  im.setPixelRgba(0, 0, 0, 0, 0, 0);
  final img.Pixel p = im.getPixel(0, 0);
  print('after setPixelRgba: r=${p.r} g=${p.g} b=${p.b} a=${p.a}');
}
