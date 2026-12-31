import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// SCRATCH (Phase 6D): segment every real photo in
/// `assets/sample signature/` into ink blobs so the labelled set can be
/// cropped to the signature only (the circled A/B marks the user drew
/// are labels, not signature content).
///
/// Prints one line per photo:
///   `id: seg0 x,y wxh ink=sol ...`
void main() {
  // SCRATCH diagnostic: segments every real photo (runs for minutes).
  // Opt-in so `flutter test` stays fast:
  //   flutter test --dart-define=SIGNACHECK_PROBES=true test/phase6d_segment_probe_test.dart
  if (!const bool.fromEnvironment('SIGNACHECK_PROBES')) {
    test('segment real photos', () {},
        skip: 'opt-in probe — pass --dart-define=SIGNACHECK_PROBES=true');
    return;
  }

  test('segment real photos', () {
    final Directory dir = Directory('assets/sample signature');
    final List<File> files = dir
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.toLowerCase().endsWith('.jpg'))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));

    final StringBuffer out = StringBuffer();
    for (final File file in files) {
      final String id = file.uri.pathSegments.last.replaceAll('.jpg', '');
      final img.Image? decoded = img.decodeImage(file.readAsBytesSync());
      if (decoded == null) {
        out.writeln('$id: UNREADABLE');
        continue;
      }
      final img.Image image = (decoded.exif.imageIfd.hasOrientation &&
              decoded.exif.imageIfd.orientation != 1)
          ? img.bakeOrientation(decoded)
          : decoded;

      final int w = image.width;
      final int h = image.height;
      final Uint8List dark = Uint8List(w * h);
      int darkCount = 0;
      int i = 0;
      for (final img.Pixel p in image) {
        final int lum =
            ((p.r.toInt() * 77 + p.g.toInt() * 150 + p.b.toInt() * 29) ~/ 256);
        if (lum < 140) {
          dark[i] = 1;
          darkCount++;
        }
        i++;
      }

      // Connected components (8-connectivity) with iterative flood fill.
      final Int32List label = Int32List(w * h);
      final List<_Blob> blobs = <_Blob>[];
      final Int32List stack = Int32List(w * h);
      for (int start = 0; start < dark.length; start++) {
        if (dark[start] == 0 || label[start] != 0) continue;
        final _Blob blob = _Blob();
        int sp = 0;
        stack[sp++] = start;
        label[start] = blobs.length + 1;
        while (sp > 0) {
          final int p = stack[--sp];
          final int px = p % w;
          final int py = p ~/ w;
          blob.area++;
          if (px < blob.left) blob.left = px;
          if (px > blob.right) blob.right = px;
          if (py < blob.top) blob.top = py;
          if (py > blob.bottom) blob.bottom = py;
          for (int dy = -1; dy <= 1; dy++) {
            for (int dx = -1; dx <= 1; dx++) {
              if (dx == 0 && dy == 0) continue;
              final int nx = px + dx;
              final int ny = py + dy;
              if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
              final int np = ny * w + nx;
              if (dark[np] == 1 && label[np] == 0) {
                label[np] = blobs.length + 1;
                stack[sp++] = np;
              }
            }
          }
        }
        blobs.add(blob);
      }

      // Keep meaningful ink; drop specks and solid blocks (rock / table
      // edges / shadows are solid, signatures are stroke-like).
      final List<_Blob> kept = blobs.where((_Blob b) {
        if (b.area < 150) return false;
        final int bw = b.right - b.left + 1;
        final int bh = b.bottom - b.top + 1;
        final double solidity = b.area / (bw * bh);
        if (solidity > 0.65 && b.area > 5000) return false;
        return true;
      }).toList();

      // Cluster kept blobs into segments by horizontal gap.
      kept.sort((_Blob a, _Blob b) => a.left.compareTo(b.left));
      final List<List<_Blob>> segments = <List<_Blob>>[];
      final double gapLimit = w * 0.03;
      for (final _Blob b in kept) {
        if (segments.isEmpty ||
            b.left - _maxRight(segments.last) > gapLimit) {
          segments.add(<_Blob>[b]);
        } else {
          segments.last.add(b);
        }
      }

      out.write('$id ${w}x$h dark=$darkCount segs=${segments.length}');
      for (int s = 0; s < segments.length; s++) {
        final List<_Blob> seg = segments[s];
        int left = 1 << 30, top = 1 << 30, right = -1, bottom = -1;
        int ink = 0;
        for (final _Blob b in seg) {
          ink += b.area;
          if (b.left < left) left = b.left;
          if (b.top < top) top = b.top;
          if (b.right > right) right = b.right;
          if (b.bottom > bottom) bottom = b.bottom;
        }
        final int sw = right - left + 1;
        final int sh = bottom - top + 1;
        out.write(
          ' | seg$s $left,$top ${sw}x$sh ink=$ink '
          'sol=${(ink / (sw * sh)).toStringAsFixed(2)} '
          'blobs=${seg.length}',
        );
      }
      out.writeln();
    }
    final File outFile = File(
      'C:/Users/LENOVO/AppData/Local/Temp/opencode/segments.txt',
    );
    outFile.writeAsStringSync(out.toString());
    // ignore: avoid_print
    print('wrote ${files.length} photos -> ${outFile.path}');
  });
}

int _maxRight(List<_Blob> seg) {
  int m = -1;
  for (final _Blob b in seg) {
    if (b.right > m) m = b.right;
  }
  return m;
}

class _Blob {
  int area = 0;
  int left = 1 << 30;
  int top = 1 << 30;
  int right = -1;
  int bottom = -1;
}
