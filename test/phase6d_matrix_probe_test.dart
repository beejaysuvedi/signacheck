import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide ComparisonResult;
import 'package:signacheck/services/signature_comparison.dart';
import 'package:signacheck/services/signature_processor.dart';

/// SCRATCH (Phase 6D): preprocess every real photo with the production
/// pipeline (`SignatureProcessor.process`), then score every pair with
/// the on-device engine. The output doubles as:
///   - a smoke test that real photos survive Otsu/quality gates, and
///   - an objective cross-check of the visual identity labelling
///     (same-signature photos should score high against each other).
///
/// Processed PNGs are cached in temp so re-runs are fast.
void main() {
  // SCRATCH diagnostic: scores 2346 real-photo pairs (runs for hours).
  // Opt-in so `flutter test` stays fast:
  //   flutter test --dart-define=SIGNACHECK_PROBES=true test/phase6d_matrix_probe_test.dart
  if (!const bool.fromEnvironment('SIGNACHECK_PROBES')) {
    test('real photo similarity matrix', () {},
        skip: 'opt-in probe — pass --dart-define=SIGNACHECK_PROBES=true');
    return;
  }

  test('real photo similarity matrix', () {
    final Directory dir = Directory('assets/sample signature');
    final Directory cache = Directory(
      'C:/Users/LENOVO/AppData/Local/Temp/opencode/processed',
    );
    cache.createSync(recursive: true);

    final List<File> files = dir
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.toLowerCase().endsWith('.jpg'))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));

    final List<String> ids = <String>[];
    final Map<String, Uint8List> processed = <String, Uint8List>{};
    final StringBuffer log = StringBuffer();

    for (final File file in files) {
      final String id = file.uri.pathSegments.last.replaceAll('.jpg', '');
      final File cached = File('${cache.path}/$id.png');
      Uint8List? png;
      if (cached.existsSync()) {
        png = cached.readAsBytesSync();
      } else {
        try {
          final ProcessedCapture cap = SignatureProcessor.process(
            file.readAsBytesSync(),
          );
          if (!cap.hasInk) {
            log.writeln('$id: NO_INK');
            continue;
          }
          png = cap.png;
          cached.writeAsBytesSync(png);
        } on FormatException catch (e) {
          log.writeln('$id: UNREADABLE ${e.message}');
          continue;
        }
      }
      // Quality-gate view: dimensions of the processed result.
      ids.add(id);
      processed[id] = png;
    }

    log.writeln('processed ${ids.length}/${files.length} photos');

    // Full pairwise similarity matrix (i < j).
    final Map<String, double> scores = <String, double>{};
    for (int i = 0; i < ids.length; i++) {
      for (int j = i + 1; j < ids.length; j++) {
        final String a = ids[i];
        final String b = ids[j];
        try {
          final ComparisonResult r = SignatureComparison.compare(
            processed[a],
            processed[b],
          );
          scores['$a|$b'] = r.similarity;
        } on ComparisonException catch (e) {
          scores['$a|$b'] = -1;
          log.writeln('ERR $a vs $b: ${e.code}');
        }
      }
    }

    // Per photo: top 5 matches with scores (matrix cross-check).
    for (final String id in ids) {
      final List<MapEntry<String, double>> matches = scores.entries
          .where((MapEntry<String, double> e) {
            final List<String> k = e.key.split('|');
            return k[0] == id || k[1] == id;
          })
          .map((MapEntry<String, double> e) {
            final List<String> k = e.key.split('|');
            return MapEntry<String, double>(
              k[0] == id ? k[1] : k[0],
              e.value,
            );
          })
          .toList()
        ..sort((MapEntry<String, double> a, MapEntry<String, double> b) =>
            b.value.compareTo(a.value));
      final String top = matches
          .take(5)
          .map(
            (MapEntry<String, double> m) =>
                '${m.key.substring(9)}:${(m.value * 100).toStringAsFixed(1)}',
          )
          .join(' ');
      log.writeln('$id -> $top');
    }

    final File out = File(
      'C:/Users/LENOVO/AppData/Local/Temp/opencode/matrix.txt',
    );
    out.writeAsStringSync(log.toString());
    // ignore: avoid_print
    print('wrote ${scores.length} pair scores -> ${out.path}');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
