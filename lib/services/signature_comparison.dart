import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Why a comparison could not be produced.
///
/// Codes: `empty` (missing or zero-length input), `unreadable` (bytes are
/// not a decodable image), `blank` (an image contains no visible ink).
class ComparisonException implements Exception {
  const ComparisonException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'ComparisonException($code): $message';
}

/// How alike the two signatures look after alignment.
///
/// Thresholds are the Phase 6 calibration, shared with the .NET
/// backend so both engines label the same score range the same way:
/// on the 26 labelled pairs the on-device engine scores genuine
/// captures 84.8–100% and clearly different signatures 0–61%, so the
/// match zone starts at 78 — comfortably inside that gap, and above
/// the ~75% that different signatures used to reach (which is what
/// made them read as "Similar" before).
enum ComparisonVerdict {
  verySimilar('Very similar'),
  similar('Similar'),
  somewhatSimilar('Somewhat similar'),
  different('Different');

  const ComparisonVerdict(this.label);

  final String label;

  /// The label a similarity percentage is given, using the Phase 6
  /// calibration thresholds (see the enum docs). Shared with the reports
  /// screen so an average score is always labelled exactly like the
  /// individual result it came from.
  static ComparisonVerdict fromScore(int percent) => switch (percent) {
    >= 90 => ComparisonVerdict.verySimilar,
    >= 78 => ComparisonVerdict.similar,
    >= 55 => ComparisonVerdict.somewhatSimilar,
    _ => ComparisonVerdict.different,
  };
}

/// Everything the results screen needs, computed by [SignatureComparison].
///
/// All deltas are in `0..1` where `0` means "no difference"; [similarity]
/// and [shapeScore] are in `0..1` where `1` means "identical".
class ComparisonResult {
  const ComparisonResult({
    required this.similarity,
    required this.shapeScore,
    required this.sizeDelta,
    required this.positionDelta,
    required this.aspectA,
    required this.aspectB,
    required this.centroidOffsetX,
    required this.centroidOffsetY,
    required this.differencePng,
    this.verdictOverride,
  });

  /// Overall visual similarity, `0..1`.
  final double similarity;

  /// Ink-shape overlap (intersection over union) after alignment, `0..1`.
  final double shapeScore;

  /// How different the proportions are (aspect + ink density), `0..1`.
  final double sizeDelta;

  /// How far apart the signatures sit in their frames, `0..1`.
  final double positionDelta;

  /// Bounding-box width / height of each signature.
  final double aspectA;
  final double aspectB;

  /// Signed centroid shift of B relative to A, normalized to each image's
  /// own size (positive = B sits right of / below A).
  final double centroidOffsetX;
  final double centroidOffsetY;

  /// Red/blue/steel PNG (256x128) showing where the aligned shapes
  /// overlap and where they differ.
  final Uint8List differencePng;

  /// ARGB colors used by [differencePng] — kept here so the UI legend
  /// can never drift from the engine output.
  static const int overlayAOnlyColor = 0xFFE65353;
  static const int overlayBOnlyColor = 0xFF1769E0;
  static const int overlayBothColor = 0xFFAEBBD1;
  static const int overlayBackground = 0xFFFFFFFF;

  /// Verdict chosen by the engine that produced this result, when it is
  /// not the on-device one: the .NET backend (Phase 6) calibrates its
  /// thresholds against a labelled set and returns the label directly,
  /// so the screen must not re-derive it from [similarity] with the
  /// on-device thresholds. Null for local results.
  final ComparisonVerdict? verdictOverride;

  ComparisonVerdict get verdict =>
      verdictOverride ?? ComparisonVerdict.fromScore(similarityPercent);

  int get similarityPercent => (similarity * 100).round();
  int get shapeDifferencePercent => ((1 - shapeScore) * 100).round();
  int get sizeDifferencePercent => (sizeDelta * 100).round();
  int get positionDifferencePercent => (positionDelta * 100).round();
}

/// Lightweight, deterministic image comparison for handwritten signatures.
///
/// Pipeline (identical for both inputs):
///  1. decode → bake EXIF orientation → flatten transparency onto white →
///     grayscale luminance
///  2. Otsu threshold → binary ink mask (blank images are rejected; a dark
///     class covering most of the frame flips polarity so light ink on a
///     dark surface is read correctly)
///  3. crop to the ink bounding box, scale to a shared 256x128 canvas
///     (aspect preserved, centred — normalizes resolution and margins)
///  4. alignment search: rotate B by -12°..12° (1° steps) around its own
///     centroid, re-fit, then translate so the centroids match; refine the
///     translation with a small integer offset search — keep the alignment
///     with the best overlap against A
///  5. metrics: blurred cosine similarity + stroke-tolerant overlap →
///     overall similarity; raw aspect/density and centroid offsets →
///     size/position deltas
///  6. red/blue difference overlay PNG of the aligned masks
///
/// This measures *visual* resemblance only. It cannot and does not prove
/// that a signature is genuine, forged or authorized.
abstract class SignatureComparison {
  /// Shared comparison canvas (wide, like a signature line).
  static const int canvasWidth = 256;
  static const int canvasHeight = 128;

  /// Longest side of the working masks used during the rotation search.
  static const int _workingMaxDim = 360;

  /// Rotation candidates in degrees, around each mask's own centroid.
  static const List<double> _rotationCandidates = <double>[
    -12, -11, -10, -9, -8, -7, -6, -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6,
    7, 8, 9, 10, 11, 12,
  ];

  /// Half-size of the integer translation search (in canvas pixels) that
  /// refines the centroid alignment of the best rotation candidate.
  static const int _translationSearch = 4;

  /// Distance (canvas pixels) within which two ink pixels still count as
  /// matching. Forgives pen-width differences and anti-aliased edges
  /// without rewarding genuinely different shapes.
  static const int _strokeTolerance = 2;

  /// When Otsu's dark class covers more than this share of the frame the
  /// polarity is inverted (light ink on a dark surface).
  static const double _flipInkRatio = 0.5;

  /// Weights of the two overlap signals in the overall similarity.
  static const double _pixelWeight = 0.55;
  static const double _shapeWeight = 0.45;

  static const int _minInkPixels = 12;
  static const double _minInkRatio = 0.0004;
  static const int _flatRange = 24;

  /// Compares two signature images and returns the full result.
  ///
  /// Throws [ComparisonException] with code `empty`, `unreadable` or
  /// `blank` when a meaningful comparison is impossible.
  static ComparisonResult compare(Uint8List? bytesA, Uint8List? bytesB) {
    _requireUsable(bytesA);
    _requireUsable(bytesB);

    final _Side sideA = _analyze(_decode(bytesA!));
    final _Side sideB = _analyze(_decode(bytesB!));

    final _Working workA = _downscale(sideA.crop, sideA.cropW, sideA.cropH);
    final _Working workB = _downscale(sideB.crop, sideB.cropW, sideB.cropH);
    return _finish(sideA, sideB, workA, workB);
  }

  // -------------------------------------------------------------------------
  // Steps
  // -------------------------------------------------------------------------

  static void _requireUsable(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) {
      throw const ComparisonException(
        'empty',
        'One of the signature images is missing or empty.',
      );
    }
  }

  static img.Image _decode(Uint8List bytes) {
    final img.Image? decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const ComparisonException(
        'unreadable',
        'One of the signature images could not be read.',
      );
    }
    // Phone photos carry EXIF orientation instead of rotated pixels;
    // bake it so every input arrives upright.
    if (decoded.exif.imageIfd.hasOrientation &&
        decoded.exif.imageIfd.orientation != 1) {
      return img.bakeOrientation(decoded);
    }
    return decoded;
  }

  static _Side _analyze(img.Image image) {
    final int width = image.width;
    final int height = image.height;
    final int total = width * height;

    // 1. Flatten alpha over white and build the luminance histogram.
    final Uint8List luminance = Uint8List(total);
    final Int32List hist = Int32List(256);
    int minLum = 255;
    int maxLum = 0;
    int index = 0;
    for (final img.Pixel pixel in image) {
      final int alpha = pixel.a.toInt();
      final int r = ((pixel.r * alpha + 255 * (255 - alpha)) / 255).round();
      final int g = ((pixel.g * alpha + 255 * (255 - alpha)) / 255).round();
      final int b = ((pixel.b * alpha + 255 * (255 - alpha)) / 255).round();
      final int lum = (r * 77 + g * 150 + b * 29) >> 8;
      luminance[index] = lum;
      hist[lum]++;
      if (lum < minLum) minLum = lum;
      if (lum > maxLum) maxLum = lum;
      index++;
    }

    // 2. Flat image (nothing to threshold) → blank.
    if (maxLum - minLum < _flatRange) {
      throw const ComparisonException(
        'blank',
        'A signature image has no visible ink.',
      );
    }

    final int threshold = _otsu(hist, total);
    final Uint8List mask = Uint8List(total);
    int inkCount = 0;
    for (int i = 0; i < total; i++) {
      if (luminance[i] <= threshold) {
        mask[i] = 1;
        inkCount++;
      }
    }

    // Light ink on a dark surface: Otsu marks the *background* as the
    // dark class. Signatures never cover most of a frame, so when the
    // dark class does, flip the polarity and read the light class as ink.
    if (inkCount > total * _flipInkRatio) {
      for (int i = 0; i < total; i++) {
        mask[i] = mask[i] == 1 ? 0 : 1;
      }
      inkCount = total - inkCount;
    }

    if (inkCount < _minInkPixels || inkCount < total * _minInkRatio) {
      throw const ComparisonException(
        'blank',
        'A signature image has no visible ink.',
      );
    }

    // 3. Bounding box, density and full-frame centroid.
    int left = width;
    int top = height;
    int right = -1;
    int bottom = -1;
    int sumX = 0;
    int sumY = 0;
    for (int y = 0; y < height; y++) {
      final int row = y * width;
      for (int x = 0; x < width; x++) {
        if (mask[row + x] == 1) {
          if (x < left) left = x;
          if (x > right) right = x;
          if (y < top) top = y;
          if (y > bottom) bottom = y;
          sumX += x;
          sumY += y;
        }
      }
    }

    final int boxW = right - left + 1;
    final int boxH = bottom - top + 1;
    final Uint8List crop = Uint8List(boxW * boxH);
    for (int y = 0; y < boxH; y++) {
      final int sourceRow = (top + y) * width + left;
      crop.setRange(y * boxW, y * boxW + boxW, mask, sourceRow);
    }

    return _Side(
      crop: crop,
      cropW: boxW,
      cropH: boxH,
      aspect: boxW / boxH,
      coverage: inkCount / (boxW * boxH),
      normCx: sumX / inkCount / width,
      normCy: sumY / inkCount / height,
    );
  }

  /// Otsu's method: split luminance into ink/paper at the threshold that
  /// maximizes between-class variance.
  static int _otsu(Int32List hist, int total) {
    int weightedSum = 0;
    for (int value = 0; value < 256; value++) {
      weightedSum += value * hist[value];
    }
    int sumB = 0;
    int weightB = 0;
    double bestVariance = -1;
    int bestThreshold = 127;
    for (int threshold = 0; threshold < 256; threshold++) {
      weightB += hist[threshold];
      if (weightB == 0) continue;
      final int weightF = total - weightB;
      if (weightF == 0) break;
      sumB += threshold * hist[threshold];
      final double meanB = sumB / weightB;
      final double meanF = (weightedSum - sumB) / weightF;
      final double between =
          weightB.toDouble() * weightF * (meanB - meanF) * (meanB - meanF);
      if (between > bestVariance) {
        bestVariance = between;
        bestThreshold = threshold;
      }
    }
    return bestThreshold;
  }

  static _Working _downscale(Uint8List mask, int width, int height) {
    final int longest = math.max(width, height);
    if (longest <= _workingMaxDim) {
      return _Working(mask, width, height);
    }
    final double scale = _workingMaxDim / longest;
    final int outW = math.max(1, (width * scale).round());
    final int outH = math.max(1, (height * scale).round());
    final Uint8List out = Uint8List(outW * outH);
    for (int y = 0; y < outH; y++) {
      final int sourceY = math.min(height - 1, (y / scale).floor());
      final int sourceRow = sourceY * width;
      final int targetRow = y * outW;
      for (int x = 0; x < outW; x++) {
        final int sourceX = math.min(width - 1, (x / scale).floor());
        out[targetRow + x] = mask[sourceRow + sourceX];
      }
    }
    return _Working(out, outW, outH);
  }

  static ComparisonResult _finish(
    _Side sideA,
    _Side sideB,
    _Working workA,
    _Working workB,
  ) {
    final _Canvas? fitA = _fitToCanvas(workA.mask, workA.width, workA.height);
    if (fitA == null) {
      throw const ComparisonException(
        'blank',
        'A signature image has no visible ink.',
      );
    }

    // Rotation + coarse translation search: undo capture tilt, then line
    // up the centroids, keeping the rotation with the best overlap.
    final ({double x, double y}) centroidA = _centroid(fitA.mask);
    Uint8List bestAligned = fitA.mask;
    Uint8List bestFitB = fitA.mask;
    int bestDx = 0;
    int bestDy = 0;
    double bestIou = 0;
    bool found = false;

    for (final double angle in _rotationCandidates) {
      final Uint8List rotated = angle == 0
          ? workB.mask
          : _rotate(
              workB.mask,
              workB.width,
              workB.height,
              angle,
            );
      final int rotatedW = angle == 0
          ? workB.width
          : (workB.width * math.cos(angle * math.pi / 180).abs() +
                    workB.height * math.sin(angle * math.pi / 180).abs())
                .ceil();
      final int rotatedH = angle == 0
          ? workB.height
          : (workB.width * math.sin(angle * math.pi / 180).abs() +
                    workB.height * math.cos(angle * math.pi / 180).abs())
                .ceil();
      final _Canvas? fitB = _fitToCanvas(rotated, rotatedW, rotatedH);
      if (fitB == null) continue;

      final ({double x, double y}) centroidB = _centroid(fitB.mask);
      final int dx = (centroidA.x - centroidB.x).round();
      final int dy = (centroidA.y - centroidB.y).round();
      final Uint8List aligned = _shift(fitB.mask, dx, dy);
      final double iou = _iou(fitA.mask, aligned);
      if (!found || iou > bestIou) {
        bestIou = iou;
        bestAligned = aligned;
        bestFitB = fitB.mask;
        bestDx = dx;
        bestDy = dy;
        found = true;
      }
    }
    if (!found) {
      throw const ComparisonException(
        'blank',
        'A signature image has no visible ink.',
      );
    }

    // Integer translation refinement: the centroid is only a first guess,
    // a few pixels of drift cost a lot of overlap on thin strokes.
    final int baseDx = bestDx;
    final int baseDy = bestDy;
    for (int ddy = -_translationSearch; ddy <= _translationSearch; ddy++) {
      for (int ddx = -_translationSearch; ddx <= _translationSearch; ddx++) {
        if (ddx == 0 && ddy == 0) continue;
        final Uint8List aligned = _shift(
          bestFitB,
          baseDx + ddx,
          baseDy + ddy,
        );
        final double iou = _iou(fitA.mask, aligned);
        if (iou > bestIou) {
          bestIou = iou;
          bestAligned = aligned;
          bestDx = baseDx + ddx;
          bestDy = baseDy + ddy;
        }
      }
    }

    // Soft (blurred) pixel agreement tolerates 1-2px edge differences.
    final Float32List softA = _boxBlur(fitA.mask, canvasWidth, canvasHeight);
    final Float32List softB = _boxBlur(bestAligned, canvasWidth, canvasHeight);
    final double pixelScore = _cosineSimilarity(softA, softB);

    // Stroke-tolerant overlap: ink within [_strokeTolerance] px still
    // counts as matching, so pen-width and anti-aliasing differences do
    // not dominate — genuinely different shapes still score low.
    final double shapeScore = _tolerantOverlap(fitA.mask, bestAligned);

    final double similarity =
        _pixelWeight * pixelScore + _shapeWeight * shapeScore;

    // Size / position diagnostics from the raw (unaligned) captures.
    final double aspectDelta =
        (sideA.aspect - sideB.aspect).abs() /
        math.max(sideA.aspect, sideB.aspect);
    final double coverageDelta =
        (sideA.coverage - sideB.coverage).abs() /
        math.max(math.max(sideA.coverage, sideB.coverage), 1e-6);
    final double sizeDelta =
        (0.5 * aspectDelta + 0.5 * coverageDelta).clamp(0.0, 1.0);

    final double offsetX = sideB.normCx - sideA.normCx;
    final double offsetY = sideB.normCy - sideA.normCy;
    final double positionDelta =
        (math.sqrt(offsetX * offsetX + offsetY * offsetY) / math.sqrt(2))
            .clamp(0.0, 1.0);

    final Uint8List overlay = _buildOverlay(fitA.mask, bestAligned);

    return ComparisonResult(
      similarity: similarity.clamp(0.0, 1.0),
      shapeScore: shapeScore.clamp(0.0, 1.0),
      sizeDelta: sizeDelta,
      positionDelta: positionDelta,
      aspectA: sideA.aspect,
      aspectB: sideB.aspect,
      centroidOffsetX: offsetX,
      centroidOffsetY: offsetY,
      differencePng: overlay,
    );
  }

  // -------------------------------------------------------------------------
  // Mask geometry
  // -------------------------------------------------------------------------

  /// Scales the ink bounding box into the shared canvas, aspect preserved
  /// and centred; returns null when the mask has no ink.
  static _Canvas? _fitToCanvas(Uint8List mask, int width, int height) {
    int left = width;
    int top = height;
    int right = -1;
    int bottom = -1;
    for (int y = 0; y < height; y++) {
      final int row = y * width;
      for (int x = 0; x < width; x++) {
        if (mask[row + x] == 1) {
          if (x < left) left = x;
          if (x > right) right = x;
          if (y < top) top = y;
          if (y > bottom) bottom = y;
        }
      }
    }
    if (right < 0) return null;

    final int boxW = right - left + 1;
    final int boxH = bottom - top + 1;
    final double scale = math.min(canvasWidth / boxW, canvasHeight / boxH);
    final int outW = math.max(1, (boxW * scale).round());
    final int outH = math.max(1, (boxH * scale).round());
    final int offX = ((canvasWidth - outW) / 2).round();
    final int offY = ((canvasHeight - outH) / 2).round();

    final Uint8List out = Uint8List(canvasWidth * canvasHeight);
    for (int y = 0; y < outH; y++) {
      final int sourceY = top + math.min(boxH - 1, (y / scale).floor());
      final int sourceRow = sourceY * width + left;
      final int targetRow = (offY + y) * canvasWidth + offX;
      for (int x = 0; x < outW; x++) {
        final int sourceX = math.min(boxW - 1, (x / scale).floor());
        if (mask[sourceRow + sourceX] == 1) {
          out[targetRow + x] = 1;
        }
      }
    }
    return _Canvas(out);
  }

  /// Rotates a mask around the geometric centre of its buffer (nearest
  /// neighbour, inverse mapping). The returned buffer is sized so the
  /// rotated rectangle fits without clipping.
  static Uint8List _rotate(Uint8List mask, int width, int height, double deg) {
    final double radians = deg * math.pi / 180;
    final double cos = math.cos(radians);
    final double sin = math.sin(radians);

    final int outW = (width * cos.abs() + height * sin.abs()).ceil();
    final int outH = (width * sin.abs() + height * cos.abs()).ceil();
    final Uint8List out = Uint8List(outW * outH);

    // Destination centre maps back to the source centre.
    final double dstCx = outW / 2;
    final double dstCy = outH / 2;
    final double srcCx = width / 2;
    final double srcCy = height / 2;

    for (int y = 0; y < outH; y++) {
      for (int x = 0; x < outW; x++) {
        final double dx = x + 0.5 - dstCx;
        final double dy = y + 0.5 - dstCy;
        // Inverse rotation around the source centre.
        final double sx = cos * dx + sin * dy + srcCx;
        final double sy = -sin * dx + cos * dy + srcCy;
        final int ix = sx.floor();
        final int iy = sy.floor();
        if (ix >= 0 && ix < width && iy >= 0 && iy < height) {
          if (mask[iy * width + ix] == 1) {
            out[y * outW + x] = 1;
          }
        }
      }
    }
    return out;
  }

  /// Integer translation; out-of-bounds ink is dropped.
  static Uint8List _shift(Uint8List mask, int dx, int dy) {
    if (dx == 0 && dy == 0) return mask;
    final int width = canvasWidth;
    final int height = canvasHeight;
    final Uint8List out = Uint8List(width * height);
    for (int y = 0; y < height; y++) {
      final int targetY = y + dy;
      if (targetY < 0 || targetY >= height) continue;
      final int row = y * width;
      final int targetRow = targetY * width;
      for (int x = 0; x < width; x++) {
        if (mask[row + x] == 1) {
          final int targetX = x + dx;
          if (targetX >= 0 && targetX < width) {
            out[targetRow + targetX] = 1;
          }
        }
      }
    }
    return out;
  }

  static ({double x, double y}) _centroid(
    Uint8List mask, {
    int width = canvasWidth,
    int height = canvasHeight,
  }) {
    int sumX = 0;
    int sumY = 0;
    int count = 0;
    for (int y = 0; y < height; y++) {
      final int row = y * width;
      for (int x = 0; x < width; x++) {
        if (mask[row + x] == 1) {
          sumX += x;
          sumY += y;
          count++;
        }
      }
    }
    if (count == 0) return (x: width / 2, y: height / 2);
    return (x: sumX / count, y: sumY / count);
  }

  static double _iou(Uint8List a, Uint8List b) {
    int intersection = 0;
    int union = 0;
    for (int i = 0; i < a.length; i++) {
      final bool inA = a[i] == 1;
      final bool inB = b[i] == 1;
      if (inA && inB) intersection++;
      if (inA || inB) union++;
    }
    if (union == 0) return 0;
    return intersection / union;
  }

  /// Stroke-tolerant overlap (F1 of tolerance-based precision/recall):
  /// every ink pixel of A within [_strokeTolerance] px of B counts as a
  /// hit and vice versa. Two captures of the same signature with
  /// different pen widths or anti-aliased edges score near 1; shapes
  /// that diverge by more than the tolerance score low.
  static double _tolerantOverlap(Uint8List a, Uint8List b) {
    final Uint8List dilateA = _dilate(
      a,
      canvasWidth,
      canvasHeight,
      _strokeTolerance,
    );
    final Uint8List dilateB = _dilate(
      b,
      canvasWidth,
      canvasHeight,
      _strokeTolerance,
    );
    int countA = 0;
    int countB = 0;
    int hitA = 0;
    int hitB = 0;
    for (int i = 0; i < a.length; i++) {
      if (a[i] == 1) {
        countA++;
        if (dilateB[i] == 1) hitA++;
      }
      if (b[i] == 1) {
        countB++;
        if (dilateA[i] == 1) hitB++;
      }
    }
    if (countA == 0 || countB == 0) return 0;
    final double precision = hitA / countA;
    final double recall = hitB / countB;
    if (precision + recall == 0) return 0;
    return 2 * precision * recall / (precision + recall);
  }

  /// Binary dilation with a square (Chebyshev) structuring element of the
  /// given radius, done as two separable passes with early exit.
  static Uint8List _dilate(Uint8List mask, int width, int height, int radius) {
    final Uint8List horizontal = Uint8List(width * height);
    for (int y = 0; y < height; y++) {
      final int row = y * width;
      for (int x = 0; x < width; x++) {
        final int start = x - radius < 0 ? 0 : x - radius;
        final int end = x + radius >= width ? width - 1 : x + radius;
        int value = 0;
        for (int k = start; k <= end; k++) {
          if (mask[row + k] == 1) {
            value = 1;
            break;
          }
        }
        horizontal[row + x] = value;
      }
    }
    final Uint8List out = Uint8List(width * height);
    for (int x = 0; x < width; x++) {
      for (int y = 0; y < height; y++) {
        final int start = y - radius < 0 ? 0 : y - radius;
        final int end = y + radius >= height ? height - 1 : y + radius;
        int value = 0;
        for (int k = start; k <= end; k++) {
          if (horizontal[k * width + x] == 1) {
            value = 1;
            break;
          }
        }
        out[y * width + x] = value;
      }
    }
    return out;
  }

  // -------------------------------------------------------------------------
  // Soft comparison + overlay
  // -------------------------------------------------------------------------

  /// Separable box blur (radius 2) of a binary mask into `0..1` floats.
  static Float32List _boxBlur(Uint8List mask, int width, int height) {
    const int radius = 2;
    final Float32List horizontal = Float32List(width * height);
    final Float32List out = Float32List(width * height);

    for (int y = 0; y < height; y++) {
      final int row = y * width;
      for (int x = 0; x < width; x++) {
        int sum = 0;
        int count = 0;
        for (int k = -radius; k <= radius; k++) {
          final int sx = x + k;
          if (sx < 0 || sx >= width) continue;
          sum += mask[row + sx];
          count++;
        }
        horizontal[row + x] = sum / count;
      }
    }
    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        double sum = 0;
        int count = 0;
        for (int k = -radius; k <= radius; k++) {
          final int sy = y + k;
          if (sy < 0 || sy >= height) continue;
          sum += horizontal[sy * width + x];
          count++;
        }
        out[y * width + x] = sum / count;
      }
    }
    return out;
  }

  /// Cosine similarity of two non-negative vectors, `0..1`.
  static double _cosineSimilarity(Float32List a, Float32List b) {
    double dot = 0;
    double normA = 0;
    double normB = 0;
    for (int i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    if (normA == 0 || normB == 0) return 0;
    return dot / (math.sqrt(normA) * math.sqrt(normB));
  }

  /// Red/blue/steel PNG: where the aligned shapes sit relative to each
  /// other. Colors are exposed through [ComparisonResult] constants.
  static Uint8List _buildOverlay(Uint8List a, Uint8List b) {
    final img.Image image = img.Image(width: canvasWidth, height: canvasHeight);
    for (int y = 0; y < canvasHeight; y++) {
      final int row = y * canvasWidth;
      for (int x = 0; x < canvasWidth; x++) {
        final int i = row + x;
        final bool inA = a[i] == 1;
        final bool inB = b[i] == 1;
        if (inA && inB) {
          image.setPixelRgba(x, y, 174, 187, 209, 255);
        } else if (inA) {
          image.setPixelRgba(x, y, 230, 83, 83, 255);
        } else if (inB) {
          image.setPixelRgba(x, y, 23, 105, 224, 255);
        } else {
          image.setPixelRgba(x, y, 255, 255, 255, 255);
        }
      }
    }
    return Uint8List.fromList(img.encodePng(image));
  }
}

// ---------------------------------------------------------------------------
// Internal value types
// ---------------------------------------------------------------------------

/// Full-resolution analysis of one signature image.
class _Side {
  const _Side({
    required this.crop,
    required this.cropW,
    required this.cropH,
    required this.aspect,
    required this.coverage,
    required this.normCx,
    required this.normCy,
  });

  /// The ink bounding box, copied out of the full mask.
  final Uint8List crop;
  final int cropW;
  final int cropH;

  /// Bounding-box width / height.
  final double aspect;

  /// Ink pixels / bounding-box pixels (how filled the box is).
  final double coverage;

  /// Ink centroid relative to the full frame, `0..1`.
  final double normCx;
  final double normCy;
}

/// A mask that has been scaled down for the alignment search.
class _Working {
  const _Working(this.mask, this.width, this.height);

  final Uint8List mask;
  final int width;
  final int height;
}

/// A mask that already lives on the shared comparison canvas.
class _Canvas {
  const _Canvas(this.mask);

  final Uint8List mask;
}
