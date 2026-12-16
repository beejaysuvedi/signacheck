import '../models/captured_signature.dart';

/// In-memory hand-off between the capture screens and the comparison flow.
///
/// The draw, upload and scan screens each store their result here; the
/// comparison screen (Phase 5) reads whichever two captures it needs.
/// State lives only for the app session — nothing is written to disk yet.
class SignatureSession {
  SignatureSession._();

  static CapturedSignature? drawn;
  static CapturedSignature? uploaded;
  static CapturedSignature? scanned;

  /// True once at least two signatures have been captured — enough to
  /// start a comparison.
  static bool get isReady => [drawn, uploaded, scanned]
          .where((signature) => signature != null)
          .length >=
      2;

  /// Drops all captures (used by Clear / Remove actions).
  static void reset() {
    drawn = null;
    uploaded = null;
    scanned = null;
  }
}
