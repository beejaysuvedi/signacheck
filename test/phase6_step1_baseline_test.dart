import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide ComparisonResult;
import 'package:signacheck/services/signature_comparison.dart';

import 'helpers/labelled_test_set.dart';
import 'helpers/test_images.dart';

/// STEP 1 baseline: prints the BEFORE score table for the labelled set.
///
/// Prints one row per pair and a summary (worst genuine score, best
/// different-pair score, gap). No assertions on scores: this test records
/// the state of the engine *before* the Phase 6 rework.
void main() {
  // Diagnostic table (no assertions): scores the whole labelled set.
  // Opt-in so `flutter test` stays fast:
  //   flutter test --dart-define=SIGNACHECK_PROBES=true test/phase6_step1_baseline_test.dart
  if (!const bool.fromEnvironment('SIGNACHECK_PROBES')) {
    test('STEP 1 — BEFORE score table', () {},
        skip: 'opt-in probe — pass --dart-define=SIGNACHECK_PROBES=true');
    return;
  }

  test('STEP 1 — BEFORE score table', () {
    final List<LabelledPair> pairs = buildLabelledTestSet(loadMineSign());

    // ignore: avoid_print
    print('id   | genuine | score | verdict            | shape | size | pos | description');
    // ignore: avoid_print
    print('-----+---------+-------+--------------------+-------+------+------+----------------------');

    double worstGenuine = 1;
    double bestDifferent = 0;
    String worstGenuineId = '';
    String bestDifferentId = '';

    for (final LabelledPair pair in pairs) {
      String score;
      String verdict;
      String shape;
      String size;
      String pos;
      try {
        final ComparisonResult r = SignatureComparison.compare(
          pair.bytesA,
          pair.bytesB,
        );
        score = '${r.similarityPercent}%';
        verdict = r.verdict.label;
        shape = '${r.shapeDifferencePercent}%';
        size = '${r.sizeDifferencePercent}%';
        pos = '${r.positionDifferencePercent}%';
        if (pair.genuine && r.similarity < worstGenuine) {
          worstGenuine = r.similarity;
          worstGenuineId = pair.id;
        }
        if (!pair.genuine && r.similarity > bestDifferent) {
          bestDifferent = r.similarity;
          bestDifferentId = pair.id;
        }
      } on ComparisonException catch (e) {
        score = 'ERR';
        verdict = e.code;
        shape = '-';
        size = '-';
        pos = '-';
      }
      // ignore: avoid_print
      print(
        '${pair.id.padRight(4)} | '
        '${(pair.genuine ? 'yes' : 'no').padLeft(7)} | '
        '${score.padLeft(5)} | '
        '${verdict.padRight(18)} | '
        '${shape.padLeft(5)} | '
        '${size.padLeft(4)} | '
        '${pos.padLeft(3)} | '
        '${pair.description}',
      );
    }

    // ignore: avoid_print
    print('-----+---------+-------+--------------------+-------+------+------+------');
    // ignore: avoid_print
    print(
      'worst genuine = ${(worstGenuine * 100).toStringAsFixed(1)}% ($worstGenuineId) | '
      'best different = ${(bestDifferent * 100).toStringAsFixed(1)}% ($bestDifferentId) | '
      'gap = ${((worstGenuine - bestDifferent) * 100).toStringAsFixed(1)} pts',
    );

    // Drift check: the same signature must not change score after it has
    // been scanned/degraded (the reported "Signature B changes after
    // scanning" problem).
    final Uint8List real = loadMineSign();
    final double before = SignatureComparison.compare(
      real,
      real,
    ).similarity;
    final double after = SignatureComparison.compare(
      real,
      jpegEncode(
        addNoise(blurImage(rotateImage(real, 3), 2), 12),
        quality: 55,
      ),
    ).similarity;
    // ignore: avoid_print
    print(
      'drift: identity ${(before * 100).toStringAsFixed(1)}% -> '
      'degraded scan ${(after * 100).toStringAsFixed(1)}% '
      '(delta ${((after - before) * 100).abs().toStringAsFixed(1)} pts)',
    );
  });
}
