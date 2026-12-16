import '../models/captured_signature.dart';

/// In-memory hand-off between the capture screens and the comparison flow.
///
/// The draw and upload screens each store their result here; the comparison
/// screen (Phase 5) will read both. State lives only for the app session —
/// nothing is written to disk yet.
class SignatureSession {
  SignatureSession._();

  static CapturedSignature? drawn;
  static CapturedSignature? uploaded;

  /// True once both signatures have been captured.
  static bool get isReady => drawn != null && uploaded != null;

  /// Drops both captures (used by Clear / Remove actions).
  static void reset() {
    drawn = null;
    uploaded = null;
  }
}
