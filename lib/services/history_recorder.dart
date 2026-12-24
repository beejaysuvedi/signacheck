import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../models/captured_signature.dart';
import '../models/comparison_record.dart';
import 'signature_comparison.dart';

/// Longest side of the previews stored with a history record.
///
/// Small on purpose: the previews only need to be recognisable in a list
/// row and a detail card, and they live inside the shared-preferences
/// payload with every record.
const int historyPreviewWidth = 240;

/// Builds the [ComparisonRecord] for a finished comparison.
///
/// Decoding and re-encoding three images is far too much work for the UI
/// thread, so it runs in an isolate just like the comparison itself. The
/// closure only captures sendable values (byte lists and plain objects).
Future<ComparisonRecord> buildHistoryRecord({
  required CapturedSignature signatureA,
  required CapturedSignature signatureB,
  required ComparisonResult result,
  required bool keepPreviews,
  required String engine,
}) => Isolate.run(
  () => createHistoryRecord(
    signatureA: signatureA,
    signatureB: signatureB,
    result: result,
    keepPreviews: keepPreviews,
    engine: engine,
  ),
);

/// The pure (isolate-safe) part of [buildHistoryRecord].
///
/// The record is created with an empty id — `HistoryStore.add` assigns
/// the real one when it saves.
ComparisonRecord createHistoryRecord({
  required CapturedSignature signatureA,
  required CapturedSignature signatureB,
  required ComparisonResult result,
  required bool keepPreviews,
  required String engine,
}) {
  return ComparisonRecord(
    id: '',
    dateTime: DateTime.now(),
    verdict: result.verdict,
    similarity: result.similarityPercent.toDouble(),
    method: ComparisonRecord.methodLabel(
      signatureA.source,
      signatureB.source,
    ),
    shapeDifference: result.shapeDifferencePercent,
    sizeDifference: result.sizeDifferencePercent,
    positionDifference: result.positionDifferencePercent,
    engine: engine,
    signatureA: keepPreviews ? _preview(signatureA.bytes) : null,
    signatureB: keepPreviews ? _preview(signatureB.bytes) : null,
    differencePng: keepPreviews ? result.differencePng : null,
  );
}

/// Downscaled PNG preview of one signature, or null when the bytes cannot
/// be decoded (PNG keeps the transparent background of drawn signatures,
/// which a JPEG would flatten to black).
Uint8List? _preview(Uint8List bytes) {
  try {
    final img.Image? decoded = img.decodeImage(bytes);
    if (decoded == null) return null;

    final img.Image upright =
        decoded.exif.imageIfd.hasOrientation &&
            decoded.exif.imageIfd.orientation != 1
        ? img.bakeOrientation(decoded)
        : decoded;

    final img.Image resized = upright.width > historyPreviewWidth
        ? img.copyResize(upright, width: historyPreviewWidth)
        : upright;

    return Uint8List.fromList(img.encodePng(resized));
  } catch (_) {
    // A preview is a nicety: never fail the record over it.
    return null;
  }
}
