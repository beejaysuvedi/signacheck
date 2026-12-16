import 'dart:typed_data';

/// Where a signature image came from.
enum SignatureSource {
  drawn('Drawn'),
  uploaded('Uploaded');

  const SignatureSource(this.label);

  final String label;
}

/// One captured signature image held in memory, ready for the
/// comparison flow (Phase 5).
///
/// [bytes] is a PNG for drawn signatures (transparent background) and the
/// original file bytes for uploaded ones.
class CapturedSignature {
  const CapturedSignature({
    required this.bytes,
    required this.source,
    required this.capturedAt,
  });

  final Uint8List bytes;
  final SignatureSource source;
  final DateTime capturedAt;
}
