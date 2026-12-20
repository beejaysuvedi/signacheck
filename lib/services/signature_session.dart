import '../models/captured_signature.dart';

/// In-memory hand-off between the capture screens and the comparison flow.
///
/// The draw, upload and scan screens each store their result here; the
/// comparison screen (Phase 5) reads whichever two captures it needs.
/// State lives only for the app session — nothing is written to disk yet.
///
/// Two ways of storing exist side by side:
///
///  * the per-source fields [drawn] / [uploaded] / [scanned], used when a
///    capture screen is opened on its own (from the dashboard), and
///  * the per-slot fields [slotA] / [slotB], used once the comparison
///    screen has taken ownership of a slot. The comparison screen sets
///    [pendingSlot] before it pushes a capture route, so a save lands in
///    exactly the slot that asked for it and can never overwrite the
///    other one — that is what lets both slots use the same input method.
class SignatureSession {
  SignatureSession._();

  static CapturedSignature? drawn;
  static CapturedSignature? uploaded;
  static CapturedSignature? scanned;

  /// Comparison slot the next capture is destined for: `0` = Signature A,
  /// `1` = Signature B, `null` when a capture screen was opened outside
  /// the comparison flow.
  static int? pendingSlot;

  /// Per-slot captures owned by the comparison screen. They take over
  /// from the source fields as soon as a slot is edited.
  static CapturedSignature? slotA;
  static CapturedSignature? slotB;

  /// Stores a capture from any capture screen: into the comparison slot
  /// that asked for it (see [pendingSlot]), or into the matching source
  /// field when the screen was opened standalone.
  static void capture(CapturedSignature signature) {
    final int? slot = pendingSlot;
    if (slot == 0) {
      slotA = signature;
      return;
    }
    if (slot == 1) {
      slotB = signature;
      return;
    }
    switch (signature.source) {
      case SignatureSource.drawn:
        drawn = signature;
      case SignatureSource.uploaded:
        uploaded = signature;
      case SignatureSource.scanned:
        scanned = signature;
    }
  }

  /// Drops the capture a capture screen is currently editing — the slot
  /// it was opened for, or its source field when opened standalone.
  static void clear(SignatureSource source) {
    final int? slot = pendingSlot;
    if (slot == 0) {
      slotA = null;
      return;
    }
    if (slot == 1) {
      slotB = null;
      return;
    }
    switch (source) {
      case SignatureSource.drawn:
        drawn = null;
      case SignatureSource.uploaded:
        uploaded = null;
      case SignatureSource.scanned:
        scanned = null;
    }
  }

  /// True once at least two signatures have been captured — enough to
  /// start a comparison.
  static bool get isReady => <CapturedSignature?>[
        drawn,
        uploaded,
        scanned,
        slotA,
        slotB,
      ].where((CapturedSignature? signature) => signature != null).length >=
      2;

  /// Drops all captures (used by Clear / Remove actions).
  static void reset() {
    drawn = null;
    uploaded = null;
    scanned = null;
    slotA = null;
    slotB = null;
    pendingSlot = null;
  }
}
