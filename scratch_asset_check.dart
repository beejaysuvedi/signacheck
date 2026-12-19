import 'dart:io';
import 'dart:typed_data';
import 'package:image/image.dart' as img;

void main() {
  final Uint8List bytes = File('assets/minesign.png').readAsBytesSync();
  final img.Image? im = img.decodeImage(bytes);
  if (im == null) { print('decode failed'); return; }
  int minA = 255, maxA = 0, minL = 255, maxL = 0;
  int transparentPx = 0, total = im.width * im.height;
  for (final img.Pixel p in im) {
    final int a = p.a.toInt();
    if (a < minA) minA = a;
    if (a > maxA) maxA = a;
    if (a < 128) transparentPx++;
    final int l = (p.r.toInt() * 77 + p.g.toInt() * 150 + p.b.toInt() * 29) >> 8;
    if (l < minL) minL = l;
    if (l > maxL) maxL = l;
  }
  print('minesign.png: ${im.width}x${im.height} channels=${im.numChannels} alpha[$minA..$maxA] transparentPx=$transparentPx (${(transparentPx*100/total).toStringAsFixed(1)}%) lum[$minL..$maxL]');
  print('exif orientation present: ${im.exif.imageIfd.orientation}');
  print('has bakeOrientation: ${img.bakeOrientation}');
}
