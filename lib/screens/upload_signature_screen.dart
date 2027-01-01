import 'dart:async';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/captured_signature.dart';
import '../services/app_analytics.dart';
import '../services/signature_processor.dart';
import '../services/signature_session.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../utils/app_assets.dart';
import '../widgets/buttons.dart';
import '../widgets/section_header.dart';
import '../widgets/signature_preview_card.dart';
import '../widgets/status_chip.dart';
import '../widgets/surface_card.dart';

/// Upload Signature screen: pick an image from the device gallery (or load
/// the bundled demo), preview it, then replace, remove or use it.
class UploadSignatureScreen extends StatefulWidget {
  const UploadSignatureScreen({super.key});

  @override
  State<UploadSignatureScreen> createState() => _UploadSignatureScreenState();
}

class _UploadSignatureScreenState extends State<UploadSignatureScreen> {
  final ImagePicker _picker = ImagePicker();

  Uint8List? _bytes;
  String? _sourceLabel;
  bool _picking = false;

  /// True while the photo pipeline runs. A full-resolution gallery photo
  /// takes seconds to process, so the button is disabled and shows a
  /// spinner for the whole run — the UI stays alive and a second tap
  /// cannot start a duplicate run.
  bool _enhancing = false;

  // -------------------------------------------------------------------------
  // Selection
  // -------------------------------------------------------------------------

  Future<void> _pickFromGallery() async {
    if (_picking) return;
    setState(() => _picking = true);

    try {
      final XFile? file = await _picker.pickImage(source: ImageSource.gallery);

      // null means the user closed the picker — not an error.
      if (file == null) return;

      final Uint8List bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        _showMessage('That file could not be read. Please choose another image.');
        return;
      }
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _sourceLabel = 'From gallery';
      });
    } on PlatformException catch (error) {
      _showMessage(
        error.code == 'camera_access_denied' || error.code == 'photo_access_denied'
            ? 'Permission to open the gallery was denied. '
                'Allow photo access in Settings and try again.'
            : 'Unable to open the gallery. Please try again.',
      );
    } catch (_) {
      _showMessage('Something went wrong while opening that image. Please try another file.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _useDemo() async {
    try {
      final ByteData data = await rootBundle.load(AppAssets.sampleSignature);
      final Uint8List bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _sourceLabel = 'Demo image';
      });
    } catch (_) {
      _showMessage('The demo signature could not be loaded.');
    }
  }

  void _replace() => _pickFromGallery();

  void _remove() {
    setState(() {
      _bytes = null;
      _sourceLabel = null;
    });
    SignatureSession.clear(SignatureSource.uploaded);
  }

  Future<void> _useSignature() async {
    final Uint8List? bytes = _bytes;
    if (bytes == null || _enhancing) return;
    setState(() => _enhancing = true);

    // Off the UI thread: decoding, stretching and re-encoding a
    // full-resolution photo blocks for seconds, which is exactly what
    // Android reports as an ANR ("SignaCheck isn't responding").
    final Uint8List enhanced;
    try {
      enhanced = await enhanceInBackground(bytes);
    } catch (_) {
      // The isolate itself failed to spawn or reply (the device was
      // under memory pressure, for example). The image pipeline's own
      // errors are already handled inside [enhanceSignature]; this is
      // the last line of defence so the button can never stay stuck
      // on its spinner — keep the picked image and let the user retry.
      if (mounted) setState(() => _enhancing = false);
      _showMessage('Could not process that image. Please try again.');
      return;
    }

    // Save first: the capture must survive the screen being popped or
    // disposed while the isolate was working.
    SignatureSession.capture(
      CapturedSignature(
        bytes: enhanced,
        source: SignatureSource.uploaded,
        capturedAt: DateTime.now(),
      ),
    );
    unawaited(AppAnalytics.signatureUploaded());

    if (!mounted) return;
    setState(() => _enhancing = false);
    _showMessage('Signature saved');
    Navigator.of(context).maybePop();
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Upload Signature')),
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
              'Choose a clear photo or scan of a handwritten signature. '
              'The image stays on this device.',
              style: TextStyle(
                fontSize: 14.5,
                height: 1.55,
                color: AppColors.secondaryText,
              ),
            ),
            const SizedBox(height: 14),
            if (_bytes == null) _buildEmptyState() else _buildPreview(),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Empty state
  // -------------------------------------------------------------------------

  Widget _buildEmptyState() {
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.xl,
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              color: AppColors.primaryBlueSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.photo_library_outlined,
              size: 32,
              color: AppColors.primaryBlue,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const Text(
            'No image selected',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryText,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Pick a signature image from your gallery, or try the '
            'bundled demo to see how it works.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: AppColors.secondaryText,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          PrimaryButton(
            label: 'Choose from gallery',
            icon: Icons.photo_library_outlined,
            loading: _picking,
            onPressed: _picking ? null : _pickFromGallery,
          ),
          const SizedBox(height: 12),
          SecondaryButton(
            label: 'Use demo signature',
            icon: Icons.image_outlined,
            onPressed: _picking ? null : _useDemo,
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Preview state
  // -------------------------------------------------------------------------

  Widget _buildPreview() {
    final Uint8List bytes = _bytes!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Preview'),
        SignaturePreviewCard(
          image: Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.broken_image_outlined,
                  size: 34,
                  color: AppColors.secondaryText,
                ),
                SizedBox(height: 8),
                Text(
                  'This file could not be displayed.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.secondaryText,
                  ),
                ),
              ],
            ),
          ),
          footer: Row(
            children: [
              const StatusChip(label: 'Ready', color: AppColors.success),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _sourceLabel ?? 'Image',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.secondaryText,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: SecondaryButton(
                label: 'Replace',
                icon: Icons.swap_horiz_rounded,
                onPressed: _replace,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                onPressed: _remove,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        'Remove',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    SizedBox(width: 8),
                    Icon(Icons.delete_outline_rounded, size: 19),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        PrimaryButton(
          label: 'Use this signature',
          icon: Icons.check_rounded,
          loading: _enhancing,
          onPressed: _enhancing ? null : _useSignature,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Isolate entry point
// ---------------------------------------------------------------------------

/// Runs the shared photo pipeline for a gallery image in a background
/// isolate.
///
/// Gallery images reach the comparison as the same enhanced PNG a camera
/// scan produces: [SignatureProcessor.process] bakes the EXIF orientation,
/// stretches the paper to white and trims the margins — one shared photo
/// pipeline for both capture routes. A full-resolution photo costs seconds
/// of CPU to decode, stretch and re-encode; doing that on the UI thread
/// froze the app long enough for Android to raise the "SignaCheck isn't
/// responding" (ANR) dialog, so it now runs off-thread exactly like the
/// camera route already did.
///
/// The closure captures only the byte list, which is why it is safe to
/// send across an isolate boundary.
Future<Uint8List> enhanceInBackground(Uint8List bytes) =>
    Isolate.run(() => enhanceSignature(bytes));

/// The pure (isolate-safe) part of [enhanceInBackground].
///
/// Files the pipeline cannot read keep their original bytes, exactly as
/// the synchronous version did.
Uint8List enhanceSignature(Uint8List bytes) {
  try {
    return SignatureProcessor.process(bytes).png;
  } catch (_) {
    return bytes;
  }
}
