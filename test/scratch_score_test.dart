import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart' hide ComparisonResult;
import 'package:signacheck/services/signature_comparison.dart';
import 'helpers/test_images.dart';

void main() {
  test('visual fixture pair score', () {
    final ComparisonResult r = SignatureComparison.compare(
      buildSignatureCurve(),
      buildSignatureCurve(amplitude: 24, phase: 0.4),
    );
    // ignore: avoid_print
    print('visual pair: ${r.similarityPercent}% verdict=${r.verdict.label} shape=${r.shapeDifferencePercent} size=${r.sizeDifferencePercent} pos=${r.positionDifferencePercent}');
  });
}
