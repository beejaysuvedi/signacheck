import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/captured_signature.dart';
import '../models/comparison_arguments.dart';
import '../models/comparison_record.dart';
import '../navigation/app_router.dart';
import '../services/app_analytics.dart';
import '../services/app_settings.dart';
import '../services/history_recorder.dart';
import '../services/history_store.dart';
import '../services/signature_api.dart';
import '../services/signature_comparison.dart';
import '../services/signature_session.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../widgets/buttons.dart';
import '../widgets/status_chip.dart';
import '../widgets/surface_card.dart';

/// Compares [bytesA] with [bytesB] in a background isolate.
///
/// The [Isolate.run] closure must be built at the top level: a closure
/// created inside a State method shares the State's context, which is
/// unsendable across isolates (the same lesson the camera screen learned).
Future<ComparisonResult> compareInBackground(
  Uint8List bytesA,
  Uint8List bytesB,
) =>
    Isolate.run(() => SignatureComparison.compare(bytesA, bytesB));

/// Comparison screen: two signature slots (A and B) seeded from
/// [SignatureSession], a replace sheet that offers the same three input
/// methods — draw, upload, scan — for either slot, and the main
/// "Compare Signatures" action that runs the engine in a background
/// isolate before pushing the results route.
///
/// Each slot keeps its own session capture ([SignatureSession.slotA] /
/// [SignatureSession.slotB]), so choosing a method for one slot never
/// overwrites the other.
class ComparisonScreen extends StatefulWidget {
  const ComparisonScreen({super.key});

  @override
  State<ComparisonScreen> createState() => _ComparisonScreenState();
}

class _ComparisonScreenState extends State<ComparisonScreen> {
  CapturedSignature? _slotA;
  CapturedSignature? _slotB;

  bool _comparing = false;
  String? _error;

  /// Set at build time to send comparisons to the .NET backend instead
  /// of running the on-device engine:
  /// `flutter run --dart-define=SIGNACHECK_API_URL=http://10.0.2.2:5000`.
  /// Empty (the default) keeps the original on-device behaviour.
  static const String _apiUrl = String.fromEnvironment('SIGNACHECK_API_URL');

  /// Optional HTTP Basic credentials for a backend that has auth
  /// enabled (server env `SIGNACHECK_API_USER` / `SIGNACHECK_API_PASS`):
  /// `--dart-define=SIGNACHECK_API_USER=... --dart-define=SIGNACHECK_API_PASS=...`.
  /// Empty (the default) sends no Authorization header.
  static const String _apiUser = String.fromEnvironment(
    'SIGNACHECK_API_USER',
  );
  static const String _apiPass = String.fromEnvironment(
    'SIGNACHECK_API_PASS',
  );

  SignatureApi? _api;

  /// Which engine produced the most recent result (recorded with it).
  bool _usedCloud = false;

  @override
  void dispose() {
    _api?.close();
    super.dispose();
  }

  /// Runs a comparison on the backend when one is configured *and* the
  /// user allows it (profile → "Use cloud comparison"), falling back to
  /// the on-device engine whenever the backend cannot be reached
  /// (offline, server down) so the screen keeps working.
  /// [ComparisonException] — including the backend's `rescan_required`
  /// — is *not* swallowed: it is shown to the user as-is.
  Future<ComparisonResult> _runComparison(
    Uint8List bytesA,
    Uint8List bytesB,
  ) async {
    if (_apiUrl.isEmpty || !AppSettings.instance.cloudComparison) {
      _usedCloud = false;
      return compareInBackground(bytesA, bytesB);
    }

    final SignatureApi api = _api ??= SignatureApi(
      baseUrl: _apiUrl,
      username: _apiUser.isEmpty ? null : _apiUser,
      password: _apiPass.isEmpty ? null : _apiPass,
    );
    try {
      final ComparisonResult result = await api.compare(bytesA, bytesB);
      _usedCloud = true;
      return result;
    } on SignatureApiException {
      _usedCloud = false;
      return compareInBackground(bytesA, bytesB);
    }
  }

  /// Records a finished comparison in the history store.
  ///
  /// The preview encoding runs in an isolate; any failure here is
  /// swallowed, because a comparison that already succeeded must still
  /// open its results screen.
  Future<void> _saveToHistory(
    CapturedSignature signatureA,
    CapturedSignature signatureB,
    ComparisonResult result,
  ) async {
    try {
      await AppSettings.instance.ensureLoaded();
      final ComparisonRecord record = await buildHistoryRecord(
        signatureA: signatureA,
        signatureB: signatureB,
        result: result,
        keepPreviews: AppSettings.instance.keepPreviews,
        engine: _usedCloud
            ? ComparisonRecord.cloudEngine
            : ComparisonRecord.onDeviceEngine,
      );
      await HistoryStore.instance.add(record);
    } catch (_) {
      // History is a nicety, never a failure path for the comparison.
    }
  }

  @override
  void initState() {
    super.initState();
    _loadFromSession();
  }

  /// Seeds the slots from the captures already in the session, in the
  /// order drawn → uploaded → scanned — but only the first time the
  /// screen opens. From then on each slot keeps its own session capture
  /// ([SignatureSession.slotA] / [SignatureSession.slotB]), so replacing
  /// Signature A can never overwrite Signature B (and vice versa).
  void _loadFromSession() {
    if (SignatureSession.slotA == null && SignatureSession.slotB == null) {
      final List<CapturedSignature> captures = <CapturedSignature>[
        if (SignatureSession.drawn != null) SignatureSession.drawn!,
        if (SignatureSession.uploaded != null) SignatureSession.uploaded!,
        if (SignatureSession.scanned != null) SignatureSession.scanned!,
      ];
      if (captures.isNotEmpty) SignatureSession.slotA = captures[0];
      if (captures.length > 1) SignatureSession.slotB = captures[1];
    }
    _slotA = SignatureSession.slotA;
    _slotB = SignatureSession.slotB;
  }

  CapturedSignature? _slot(int index) => index == 0 ? _slotA : _slotB;

  /// A comparison needs a capture in each slot. Both slots may use the
  /// same input method — drawing both signatures is a valid pairing —
  /// only the very same capture in both slots is rejected, since it
  /// would always say "identical".
  bool get _canCompare {
    final CapturedSignature? a = _slotA;
    final CapturedSignature? b = _slotB;
    return a != null && b != null && !identical(a, b);
  }

  // -------------------------------------------------------------------------
  // Replace / remove flows
  // -------------------------------------------------------------------------

  Future<void> _openReplaceSheet(int slot) async {
    final CapturedSignature? current = _slot(slot);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.xl),
        ),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  slot == 0 ? 'Replace signature A' : 'Replace signature B',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Choose how to capture the signature.',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.secondaryText,
                  ),
                ),
                const SizedBox(height: 14),
                // Both slots always offer exactly the same three input
                // methods — each save lands in its own slot (see
                // SignatureSession.pendingSlot), so the same method can
                // be picked for A and B without them colliding.
                _SheetOption(
                  icon: Icons.draw_rounded,
                  label: 'Draw signature',
                  onTap: () => _startReplace(
                    slot,
                    AppRoutes.drawSignature,
                  ),
                ),
                _SheetOption(
                  icon: Icons.upload_file_rounded,
                  label: 'Upload signature',
                  onTap: () => _startReplace(
                    slot,
                    AppRoutes.uploadSignature,
                  ),
                ),
                _SheetOption(
                  icon: Icons.document_scanner_outlined,
                  label: 'Scan with camera',
                  onTap: () => _startReplace(
                    slot,
                    AppRoutes.scanSignature,
                  ),
                ),
                if (current != null) ...[
                  const Divider(height: 28),
                  _SheetOption(
                    icon: Icons.delete_outline_rounded,
                    label: 'Remove signature',
                    color: AppColors.error,
                    onTap: () => _removeSlot(slot),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  /// Pushes [route] with this slot marked as the capture's destination
  /// ([SignatureSession.pendingSlot]). The capture screen stores its
  /// result in that slot only, so saving into A never touches B — and
  /// both slots may use the same input method. Backing out without
  /// saving leaves the slot exactly as it was.
  Future<void> _startReplace(int slot, String route) async {
    Navigator.of(context).pop(); // close the sheet
    SignatureSession.pendingSlot = slot;
    try {
      await Navigator.of(context).pushNamed(route);
    } finally {
      SignatureSession.pendingSlot = null;
    }
    if (!mounted) return;

    final CapturedSignature? captured =
        slot == 0 ? SignatureSession.slotA : SignatureSession.slotB;
    if (captured == null) return;

    setState(() {
      if (slot == 0) {
        _slotA = captured;
      } else {
        _slotB = captured;
      }
    });
  }

  void _removeSlot(int slot) {
    Navigator.of(context).pop(); // close the sheet
    final SignatureSource? source = _slot(slot)?.source;
    switch (source) {
      case SignatureSource.drawn:
        SignatureSession.drawn = null;
      case SignatureSource.uploaded:
        SignatureSession.uploaded = null;
      case SignatureSource.scanned:
        SignatureSession.scanned = null;
      case null:
        break;
    }
    if (slot == 0) {
      SignatureSession.slotA = null;
    } else {
      SignatureSession.slotB = null;
    }
    setState(() {
      if (slot == 0) {
        _slotA = null;
      } else {
        _slotB = null;
      }
    });
  }

  // -------------------------------------------------------------------------
  // Compare
  // -------------------------------------------------------------------------

  Future<void> _compare() async {
    final CapturedSignature? a = _slotA;
    final CapturedSignature? b = _slotB;
    if (!_canCompare || _comparing || a == null || b == null) return;

    final Uint8List bytesA = a.bytes;
    final Uint8List bytesB = b.bytes;
    setState(() {
      _comparing = true;
      _error = null;
    });
    unawaited(AppAnalytics.comparisonStarted(
      methodA: a.source.name,
      methodB: b.source.name,
    ));

    try {
      final ComparisonResult result = await _runComparison(
        bytesA,
        bytesB,
      );
      unawaited(AppAnalytics.comparisonCompleted(
        methodA: a.source.name,
        methodB: b.source.name,
        success: true,
      ));
      if (!mounted) return;
      await _saveToHistory(a, b, result);
      if (!mounted) return;
      await Navigator.of(context).pushNamed(
        AppRoutes.results,
        arguments: ComparisonArguments(
          result: result,
          signatureA: a,
          signatureB: b,
        ),
      );
    } on ComparisonException catch (error) {
      unawaited(AppAnalytics.comparisonCompleted(
        methodA: a.source.name,
        methodB: b.source.name,
        success: false,
      ));
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      unawaited(AppAnalytics.comparisonCompleted(
        methodA: a.source.name,
        methodB: b.source.name,
        success: false,
      ));
      if (mounted) {
        setState(() {
          _error =
              'Something went wrong while comparing. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _comparing = false);
    }
  }

  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Compare Signatures')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.sm,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            const Text(
              'Pick two signatures to compare. They are processed only on '
              'this device.',
              style: TextStyle(
                fontSize: 14.5,
                height: 1.55,
                color: AppColors.secondaryText,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _SlotCard(
                    index: 0,
                    signature: _slotA,
                    onReplace: () => _openReplaceSheet(0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SlotCard(
                    index: 1,
                    signature: _slotB,
                    onReplace: () => _openReplaceSheet(1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (!_canCompare)
              const InfoBanner(
                icon: Icons.info_outline_rounded,
                title: 'Two signatures needed',
                message:
                    'Add a different signature to each slot — for example '
                    'draw one and upload another.',
              ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              InfoBanner(
                icon: Icons.error_outline_rounded,
                title: 'Comparison failed',
                message: _error,
                color: AppColors.error,
                background: AppColors.errorSoft,
              ),
            ],
            const SizedBox(height: 16),
            PrimaryButton(
              label: 'Compare Signatures',
              icon: Icons.compare_arrows_rounded,
              loading: _comparing,
              onPressed: _canCompare && !_comparing ? _compare : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Slot card
// ---------------------------------------------------------------------------

class _SlotCard extends StatelessWidget {
  const _SlotCard({
    required this.index,
    required this.signature,
    required this.onReplace,
  });

  final int index;
  final CapturedSignature? signature;
  final VoidCallback onReplace;

  static Color _sourceColor(SignatureSource source) => switch (source) {
    SignatureSource.drawn => AppColors.primaryBlue,
    SignatureSource.uploaded => AppColors.accentCyan,
    SignatureSource.scanned => AppColors.success,
  };

  @override
  Widget build(BuildContext context) {
    final CapturedSignature? captured = signature;

    return SurfaceCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  index == 0 ? 'Signature A' : 'Signature B',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryText,
                  ),
                ),
              ),
              if (captured != null) ...[
                const SizedBox(width: 6),
                StatusChip(
                  label: captured.source.label,
                  color: _sourceColor(captured.source),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Container(
            height: 104,
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: AppColors.divider),
            ),
            clipBehavior: Clip.antiAlias,
            child: captured == null
                ? const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.add_photo_alternate_outlined,
                        size: 28,
                        color: AppColors.secondaryText,
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Empty',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.secondaryText,
                        ),
                      ),
                    ],
                  )
                : Padding(
                    padding: const EdgeInsets.all(8),
                    child: Image.memory(
                      captured.bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        size: 26,
                        color: AppColors.secondaryText,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          SecondaryButton(
            label: captured == null ? 'Add' : 'Replace',
            onPressed: onReplace,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom-sheet option
// ---------------------------------------------------------------------------

class _SheetOption extends StatelessWidget {
  const _SheetOption({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = AppColors.primaryBlue,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Icon(icon, size: 19, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: color == AppColors.error
                      ? AppColors.error
                      : AppColors.primaryText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
