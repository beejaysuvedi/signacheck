import 'dart:typed_data';

// flutter_test also exports a `ComparisonResult` (golden comparisons) —
// hide it so the engine's type wins.
import 'package:flutter_test/flutter_test.dart' hide ComparisonResult;
import 'package:image/image.dart' as img;
import 'package:signacheck/services/signature_comparison.dart';

import 'helpers/test_images.dart';

ComparisonResult _compare(Uint8List? a, Uint8List? b) =>
    SignatureComparison.compare(a, b);

void _expectCode(Future<void> Function() run, String code) {
  expect(
    run,
    throwsA(
      isA<ComparisonException>().having(
        (ComparisonException e) => e.code,
        'code',
        code,
      ),
    ),
  );
}

void main() {
  group('SignatureComparison — input handling', () {
    test('null input throws empty', () {
      _expectCode(
        () async => _compare(null, buildSignatureCurve()),
        'empty',
      );
    });

    test('zero-length input throws empty', () {
      _expectCode(
        () async => _compare(Uint8List(0), buildSignatureCurve()),
        'empty',
      );
    });

    test('undecodable bytes throw unreadable', () {
      final Uint8List garbage = Uint8List.fromList(
        List<int>.generate(96, (int i) => (i * 37) % 251),
      );
      _expectCode(
        () async => _compare(garbage, buildSignatureCurve()),
        'unreadable',
      );
    });

    test('all-white photo throws blank', () {
      _expectCode(
        () async => _compare(buildBlankPhoto(), buildSignatureCurve()),
        'blank',
      );
      _expectCode(
        () async => _compare(buildSignatureCurve(), buildBlankPhoto()),
        'blank',
      );
    });
  });

  group('SignatureComparison — verdict thresholds', () {
    ComparisonResult resultWith(double similarity) => ComparisonResult(
      similarity: similarity,
      shapeScore: similarity,
      sizeDelta: 0,
      positionDelta: 0,
      aspectA: 3,
      aspectB: 3,
      centroidOffsetX: 0,
      centroidOffsetY: 0,
      differencePng: Uint8List(0),
    );

    test('maps percentages onto the four verdicts', () {
      // Phase 6 calibration: 90 / 78 / 55 (identical to the backend).
      expect(resultWith(0.90).verdict, ComparisonVerdict.verySimilar);
      expect(resultWith(0.894).verdict, ComparisonVerdict.similar);
      expect(resultWith(0.78).verdict, ComparisonVerdict.similar);
      expect(resultWith(0.774).verdict, ComparisonVerdict.somewhatSimilar);
      expect(resultWith(0.55).verdict, ComparisonVerdict.somewhatSimilar);
      expect(resultWith(0.544).verdict, ComparisonVerdict.different);
      expect(resultWith(0.0).verdict, ComparisonVerdict.different);
    });

    test('percent getters round correctly', () {
      final ComparisonResult r = resultWith(0.847);
      expect(r.similarityPercent, 85);
      expect(r.shapeDifferencePercent, 15);
    });
  });

  group('SignatureComparison — similarity scoring', () {
    test('identical signatures score ~100% and are very similar', () {
      final Uint8List a = buildSignatureCurve();
      final Uint8List b = buildSignatureCurve();
      final ComparisonResult r = _compare(a, b);
      expect(r.similarity, greaterThanOrEqualTo(0.97));
      expect(r.similarityPercent, greaterThanOrEqualTo(97));
      expect(r.shapeScore, greaterThanOrEqualTo(0.97));
      expect(r.verdict, ComparisonVerdict.verySimilar);
      expect(r.sizeDelta, lessThan(0.02));
      expect(r.positionDelta, lessThan(0.02));
    });

    test('transparent-background (drawn) PNGs compare identically', () {
      final Uint8List a = buildSignatureCurve(transparent: true);
      final Uint8List b = buildSignatureCurve(transparent: true);
      final ComparisonResult r = _compare(a, b);
      expect(r.similarity, greaterThanOrEqualTo(0.97));
      expect(r.verdict, ComparisonVerdict.verySimilar);
    });

    test('comparison is deterministic', () {
      final Uint8List a = buildSignatureCurve();
      final Uint8List b = buildSignatureCurve(amplitude: 24, phase: 0.5);
      final double first = _compare(a, b).similarity;
      final double second = _compare(a, b).similarity;
      expect(second, first);
    });

    test('slightly different signature scores high but below identical', () {
      final ComparisonResult r = _compare(
        buildSignatureCurve(),
        buildSignatureCurve(amplitude: 22, phase: 0.15),
      );
      expect(r.similarity, greaterThanOrEqualTo(0.70));
      expect(r.similarity, lessThan(0.97));
      expect(
        r.verdict,
        anyOf(
          ComparisonVerdict.verySimilar,
          ComparisonVerdict.similar,
        ),
      );
    });

    test('tilted capture (8°) is mostly corrected by the rotation search', () {
      final Uint8List straight = buildSignatureCurve();
      final Uint8List tilted = rotateImage(straight, 8);
      final ComparisonResult r = _compare(straight, tilted);
      expect(r.similarity, greaterThanOrEqualTo(0.90));
      expect(r.verdict, ComparisonVerdict.verySimilar);
    });

    test('mirrored signature scores low', () {
      // cycles: 2 — a 1.5-cycle sine happens to be mirror-symmetric, so
      // the mirrored variant must use an asymmetric wave.
      final ComparisonResult r = _compare(
        buildSignatureCurve(cycles: 2),
        buildSignatureCurve(cycles: 2, mirrored: true),
      );
      expect(r.similarity, lessThan(0.55));
      expect(
        r.verdict,
        anyOf(
          ComparisonVerdict.different,
          ComparisonVerdict.somewhatSimilar,
        ),
      );
    });

    test('a totally different shape (loop vs curve) scores low', () {
      final ComparisonResult r = _compare(
        buildSignatureCurve(),
        buildLoopSignature(),
      );
      expect(r.similarity, lessThan(0.55));
      expect(
        r.verdict,
        anyOf(
          ComparisonVerdict.different,
          ComparisonVerdict.somewhatSimilar,
        ),
      );
    });

    test('different proportions report a large size difference', () {
      final ComparisonResult r = _compare(
        buildSignatureCurve(width: 360, height: 90, amplitude: 12),
        buildSignatureCurve(width: 180, height: 300, amplitude: 60),
      );
      expect(r.sizeDelta, greaterThanOrEqualTo(0.25));
      expect(r.sizeDifferencePercent, greaterThanOrEqualTo(25));
      expect(r.aspectA, greaterThan(r.aspectB));
    });

    test('shifted placement reports a position difference', () {
      final ComparisonResult r = _compare(
        buildSignatureCurve(),
        buildSignatureCurve(shiftX: 25),
      );
      expect(r.positionDelta, greaterThan(0.03));
      expect(r.positionDifferencePercent, greaterThan(3));
      // Same shape — still recognized as the same signature.
      expect(r.similarity, greaterThanOrEqualTo(0.85));
    });
  });

  group('SignatureComparison — difference overlay', () {
    test('overlay is a decodable 256x128 PNG', () {
      final ComparisonResult r = _compare(
        buildSignatureCurve(),
        buildLoopSignature(),
      );
      final img.Image? decoded = img.decodeImage(r.differencePng);
      expect(decoded, isNotNull);
      expect(decoded!.width, SignatureComparison.canvasWidth);
      expect(decoded.height, SignatureComparison.canvasHeight);
    });

    test('identical signatures produce only overlap (steel) ink', () {
      final ComparisonResult r = _compare(
        buildSignatureCurve(),
        buildSignatureCurve(),
      );
      final img.Image decoded = img.decodeImage(r.differencePng)!;
      bool sawRed = false;
      bool sawBlue = false;
      for (final img.Pixel p in decoded) {
        if (p.r == 255 && p.g == 255 && p.b == 255) continue;
        if (p.r == 0xE6 && p.g == 0x53 && p.b == 0x53) sawRed = true;
        if (p.r == 0x17 && p.g == 0x69 && p.b == 0xE0) sawBlue = true;
      }
      expect(sawRed, isFalse);
      expect(sawBlue, isFalse);
    });

    test('different signatures show both A-only and B-only ink', () {
      final ComparisonResult r = _compare(
        buildSignatureCurve(),
        buildLoopSignature(),
      );
      final img.Image decoded = img.decodeImage(r.differencePng)!;
      bool sawRed = false;
      bool sawBlue = false;
      for (final img.Pixel p in decoded) {
        if (p.r == 0xE6 && p.g == 0x53 && p.b == 0x53) sawRed = true;
        if (p.r == 0x17 && p.g == 0x69 && p.b == 0xE0) sawBlue = true;
      }
      expect(sawRed, isTrue, reason: 'A-only ink should be visible');
      expect(sawBlue, isTrue, reason: 'B-only ink should be visible');
    });
  });
}
