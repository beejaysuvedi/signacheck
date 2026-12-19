import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'helpers/labelled_test_set.dart';

/// STEP 1/5 helper: exports the labelled test set as PNG/JPEG files plus a
/// manifest so the .NET scoring tests can run against exactly the same
/// images the Flutter baseline table used.
///
/// Run with: flutter test test/phase6_export_fixtures_test.dart
void main() {
  test('export labelled fixtures for the backend tests', () {
    final Directory dir = Directory('backend/SignaCheck.Tests/Fixtures');
    dir.createSync(recursive: true);

    // Start from a clean slate so removed pairs disappear from the manifest.
    for (final FileSystemEntity e in dir.listSync()) {
      if (e is File) e.deleteSync();
    }

    final List<Map<String, Object>> manifest = <Map<String, Object>>[];
    for (final LabelledPair pair in buildLabelledTestSet(loadMineSign())) {
      final String extA = _extension(pair.bytesA);
      final String extB = _extension(pair.bytesB);
      final String nameA = '${pair.id}_a.$extA';
      final String nameB = '${pair.id}_b.$extB';
      File('${dir.path}/$nameA').writeAsBytesSync(pair.bytesA);
      File('${dir.path}/$nameB').writeAsBytesSync(pair.bytesB);
      manifest.add(<String, Object>{
        'id': pair.id,
        'genuine': pair.genuine,
        'description': pair.description,
        'a': nameA,
        'b': nameB,
      });
    }

    File('${dir.path}/manifest.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(manifest),
    );
    // ignore: avoid_print
    print('exported ${manifest.length} pairs to ${dir.path}');
  });
}

String _extension(Uint8List bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'jpg';
  }
  return 'png';
}
