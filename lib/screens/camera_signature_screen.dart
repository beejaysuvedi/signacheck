import 'dart:async';
import 'dart:isolate';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/captured_signature.dart';
import '../services/app_analytics.dart';
import '../services/camera_crop.dart';
import '../services/signature_processor.dart';
import '../services/signature_session.dart';
import '../theme/app_colors.dart';
import '../widgets/buttons.dart';
import '../widgets/signature_preview_card.dart';
import '../widgets/status_chip.dart';

/// Scan Signature screen: live camera with a framing guide that decides
/// the crop, photo capture, a review of the cropped region, an optional
/// adjustable crop quad, background/contrast enhancement, then hand the
/// cleaned signature to [SignatureSession].
class CameraSignatureScreen extends StatefulWidget {
  const CameraSignatureScreen({super.key});

  @override
  State<CameraSignatureScreen> createState() => _CameraSignatureScreenState();
}

enum _Stage { starting, permissionDenied, failed, live, review, editing, processing, preview }

class _CameraSignatureScreenState extends State<CameraSignatureScreen> {
  CameraController? _controller;
  _Stage _stage = _Stage.starting;
  String _errorMessage = '';
  bool _promptBlocked = false;
  bool _busy = false;
  bool _flashOn = false;

  /// The whole upright photo, kept as captured so the editor can re-crop
  /// from it; never overwritten by the crop.
  Uint8List? _photo;
  int _photoW = 0;
  int _photoH = 0;

  /// The guide's cut of [_photo] — a separate copy, so the original stays
  /// intact while the cropped region is processed and compared.
  Uint8List? _cropped;
  int _cropW = 0;
  int _cropH = 0;

  SignatureQuad _quad = const SignatureQuad.full();
  ProcessedCapture? _processed;

  /// The live preview widget itself; the guide is painted inside it and
  /// measured from it, so preview scaling, letterboxing and the plugin's
  /// own rotation are part of the measurement.
  final GlobalKey _previewKey = GlobalKey();

  // -------------------------------------------------------------------------
  // Camera lifecycle
  // -------------------------------------------------------------------------

  @override
  void initState() {
    super.initState();
    _startCamera();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _startCamera() async {
    setState(() {
      _stage = _Stage.starting;
      _errorMessage = '';
      _promptBlocked = false;
    });

    CameraController? controller;
    try {
      final List<CameraDescription> cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('noCamera', 'No camera was found on this device.');
      }
      final CameraDescription description = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      controller = CameraController(
        description,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await controller.initialize();

      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _stage = _Stage.live;
      });
    } on CameraException catch (error) {
      await controller?.dispose();
      if (!mounted) return;
      final bool denied =
          error.code == 'CameraAccessDenied' ||
          error.code == 'CameraAccessDeniedWithoutPrompt';
      setState(() {
        _stage = denied ? _Stage.permissionDenied : _Stage.failed;
        _promptBlocked = error.code == 'CameraAccessDeniedWithoutPrompt';
        _errorMessage =
            denied ? '' : (error.description ?? 'The camera could not be started.');
      });
    } catch (_) {
      await controller?.dispose();
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _errorMessage = 'The camera could not be started.';
      });
    }
  }

  // -------------------------------------------------------------------------
  // Capture -> edit -> process -> preview
  // -------------------------------------------------------------------------

  Future<void> _capture() async {
    final CameraController? controller = _controller;
    if (controller == null || _busy || _stage != _Stage.live) return;

    // Measure the guide from the very widget it is painted in, before the
    // shutter fires. Preview scaling, letterboxing and the plugin's own
    // rotation are already part of that measurement, so the rectangle the
    // user framed is the rectangle that gets cropped.
    final Size? previewSize = _previewSize();
    if (previewSize == null) {
      _showMessage('The camera preview is not ready yet. Please try again.');
      return;
    }
    final CropBox guide = guideFrame(previewSize.width, previewSize.height);

    setState(() => _busy = true);
    try {
      final XFile file = await controller.takePicture();
      final Uint8List raw = await file.readAsBytes();
      if (raw.isEmpty) {
        throw const FormatException('empty capture');
      }
      // One isolate round-trip: bake EXIF orientation, stand the capture
      // upright if it came back on its side, measure, and cut the framed
      // region out of the full-resolution photo.
      final ({
        Uint8List photo,
        int photoWidth,
        int photoHeight,
        Uint8List crop,
        int cropWidth,
        int cropHeight,
      }) prepared = await _cropCapture(
        raw,
        guide,
        previewSize.width,
        previewSize.height,
        _captureRotation(controller),
      );
      if (!mounted) return;
      setState(() {
        _photo = prepared.photo;
        _photoW = prepared.photoWidth;
        _photoH = prepared.photoHeight;
        _cropped = prepared.crop;
        _cropW = prepared.cropWidth;
        _cropH = prepared.cropHeight;
        _quad = _quadFromGuide(
          guide,
          previewSize,
          prepared.photoWidth,
          prepared.photoHeight,
        );
        _processed = null;
        _stage = _Stage.review;
      });
    } on FormatException {
      if (!mounted) return;
      _showMessage('The photo came back empty. Please try again.');
    } on CameraException catch (error) {
      if (!mounted) return;
      _showMessage(error.description ?? 'Could not take the photo. Please try again.');
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not take the photo. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Size of the live preview widget — the coordinate space the guide is
  /// drawn in. Null until it has been laid out.
  Size? _previewSize() {
    final RenderObject? render = _previewKey.currentContext?.findRenderObject();
    if (render is! RenderBox || !render.attached || !render.hasSize) {
      return null;
    }
    return render.size;
  }

  /// The guide as a normalized quad over the upright photo, so the crop
  /// editor opens on exactly the region that was captured and can be
  /// widened or narrowed from there.
  SignatureQuad _quadFromGuide(
    CropBox guide,
    Size previewSize,
    int photoWidth,
    int photoHeight,
  ) {
    final CropBox box = photoCropRect(
      guide: guide,
      previewWidth: previewSize.width,
      previewHeight: previewSize.height,
      imageWidth: photoWidth,
      imageHeight: photoHeight,
    );
    final double u0 = photoWidth > 0 ? box.left / photoWidth : 0;
    final double v0 = photoHeight > 0 ? box.top / photoHeight : 0;
    final double u1 = photoWidth > 0 ? box.right / photoWidth : 1;
    final double v1 = photoHeight > 0 ? box.bottom / photoHeight : 1;
    return SignatureQuad(
      topLeft: QuadPoint(u0, v0),
      topRight: QuadPoint(u1, v0),
      bottomRight: QuadPoint(u1, v1),
      bottomLeft: QuadPoint(u0, v1),
    );
  }

  /// Sensor-based correction for a capture that came back on its side —
  /// see [captureRotationDegrees]. Zero when the photo's own EXIF
  /// orientation already puts it upright.
  int _captureRotation(CameraController controller) => captureRotationDegrees(
    sensorOrientation: controller.description.sensorOrientation,
    deviceOrientationDegrees: switch (controller.value.deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    },
  );

  Future<void> _rotate() => _applyTransform(rotationDegrees: 90);

  Future<void> _flip() => _applyTransform(flipHorizontal: true);

  Future<void> _applyTransform({
    int rotationDegrees = 0,
    bool flipHorizontal = false,
  }) async {
    final Uint8List? photo = _photo;
    if (photo == null || _busy) return;
    setState(() => _busy = true);

    try {
      final Uint8List transformed = await _transformPhoto(
        photo,
        rotationDegrees: rotationDegrees,
        flipHorizontal: flipHorizontal,
      );
      if (!mounted) return;
      setState(() {
        _photo = transformed;
        if (rotationDegrees % 180 != 0) {
          final int swapped = _photoW;
          _photoW = _photoH;
          _photoH = swapped;
        }
        _quad = const SignatureQuad.full();
      });
    } catch (_) {
      if (!mounted) return;
      _showMessage(
        rotationDegrees != 0
            ? 'Could not rotate this photo.'
            : 'Could not flip this photo.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _resetQuad() {
    if (_busy) return;
    setState(() => _quad = const SignatureQuad.full());
  }

  /// Accept the framed crop: only the region inside the guide is
  /// processed, the rest of the photo is never looked at.
  Future<void> _acceptCrop() async {
    final Uint8List? cropped = _cropped;
    if (cropped == null) return;
    await _process(cropped, const SignatureQuad.full(), _Stage.review);
  }

  /// Process the photo currently under edit — the whole capture with the
  /// adjustable quad on top of it.
  Future<void> _processEditedPhoto() async {
    final Uint8List? photo = _photo;
    if (photo == null) return;
    await _process(photo, _quad, _Stage.editing);
  }

  Future<void> _process(
    Uint8List bytes,
    SignatureQuad quad,
    _Stage failedStage,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _stage = _Stage.processing;
    });

    try {
      final ProcessedCapture result = await _processPhoto(bytes, quad);
      if (!mounted) return;
      if (!result.hasInk) {
        setState(() => _stage = failedStage);
        _showMessage(
          'No signature found in the photo. Move closer or brighten the '
          'lighting, then try again.',
        );
        return;
      }
      setState(() {
        _processed = result;
        _stage = _Stage.preview;
      });
      unawaited(AppAnalytics.cameraScanCompleted());
    } on FormatException {
      if (!mounted) return;
      setState(() => _stage = failedStage);
      _showMessage('That photo could not be read. Please retake it.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _stage = failedStage);
      _showMessage('Something went wrong while processing. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _useSignature() {
    final ProcessedCapture? processed = _processed;
    if (processed == null) return;

    SignatureSession.capture(
      CapturedSignature(
        bytes: processed.png,
        source: SignatureSource.scanned,
        capturedAt: DateTime.now(),
      ),
    );
    _showMessage('Signature saved');
    Navigator.of(context).maybePop();
  }

  Future<void> _retake() async {
    setState(() {
      _processed = null;
      _photo = null;
      _photoW = 0;
      _photoH = 0;
      _cropped = null;
      _cropW = 0;
      _cropH = 0;
      _quad = const SignatureQuad.full();
      _flashOn = false;
      _stage = _Stage.live;
    });
    try {
      await _controller?.setFlashMode(FlashMode.off);
    } catch (_) {
      // Torch state is cosmetic here; the preview still works.
    }
  }

  void _cropAgain() {
    setState(() {
      _processed = null;
      _stage = _Stage.editing;
    });
  }

  // -------------------------------------------------------------------------
  // Small helpers
  // -------------------------------------------------------------------------

  Future<void> _toggleFlash() async {
    final CameraController? controller = _controller;
    if (controller == null || _stage != _Stage.live || _busy) return;
    final bool next = !_flashOn;
    setState(() => _flashOn = next);
    try {
      await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
    } catch (_) {
      if (!mounted) return;
      setState(() => _flashOn = false);
      _showMessage('Flash is not available on this camera.');
    }
  }

  void _close() => Navigator.of(context).maybePop();

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_stage == _Stage.preview) return _buildPreview();

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            _topBar(showFlash: _stage == _Stage.live),
            Expanded(child: _buildStageBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildStageBody() {
    switch (_stage) {
      case _Stage.starting:
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 34,
                height: 34,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: AppColors.accentCyan,
                ),
              ),
              SizedBox(height: 16),
              Text(
                'Starting camera…',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.onDarkTextMuted,
                ),
              ),
            ],
          ),
        );
      case _Stage.permissionDenied:
        return _StatusView(
          icon: Icons.no_photography_outlined,
          title: 'Camera access needed',
          message: _promptBlocked
              ? 'Camera access is turned off for SignaCheck. Allow the camera '
                  'in your device settings, then try again.'
              : 'SignaCheck needs the camera to scan a handwritten signature. '
                  'Photos stay on this device and are never uploaded.',
          retryLabel: 'Try again',
          retryKey: const ValueKey('camera-permission-retry'),
          onRetry: _startCamera,
          secondaryLabel: 'Go back',
          onSecondary: _close,
        );
      case _Stage.failed:
        return _StatusView(
          icon: Icons.videocam_off_outlined,
          title: 'Camera could not start',
          message: _errorMessage.isEmpty
              ? 'Something went wrong while starting the camera.'
              : _errorMessage,
          retryLabel: 'Try again',
          retryKey: const ValueKey('camera-retry'),
          onRetry: _startCamera,
          secondaryLabel: 'Go back',
          onSecondary: _close,
        );
      case _Stage.live:
        return _buildLiveView();
      case _Stage.review:
        return _buildReview();
      case _Stage.editing:
        return _buildEditor();
      case _Stage.processing:
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 34,
                height: 34,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: AppColors.accentCyan,
                ),
              ),
              SizedBox(height: 16),
              Text(
                'Enhancing the photo…',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.onDarkTextMuted,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'Cleaning the background and trimming margins',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.onDarkTextFaint,
                ),
              ),
            ],
          ),
        );
      case _Stage.preview:
        return const SizedBox.shrink();
    }
  }

  Widget _topBar({required bool showFlash}) {
    final String title = switch (_stage) {
      _Stage.review => 'Check Crop',
      _Stage.editing || _Stage.processing => 'Adjust Crop',
      _ => 'Scan Signature',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('close-camera'),
            onPressed: _close,
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded, color: Colors.white),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.onDarkText,
              ),
            ),
          ),
          if (showFlash)
            IconButton(
              key: const ValueKey('toggle-flash'),
              onPressed: _toggleFlash,
              tooltip: 'Flash',
              icon: Icon(
                _flashOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                color: _flashOn ? AppColors.accentCyan : AppColors.onDarkTextMuted,
              ),
            ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Live camera + guide
  // -------------------------------------------------------------------------

  Widget _buildLiveView() {
    final CameraController? controller = _controller;
    if (controller == null) return const SizedBox.shrink();

    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.black),
              // The guide is painted *inside* the preview widget, in the
              // preview's own coordinates: whatever scaling, letterboxing
              // or rotation the plugin applies, the rectangle on screen is
              // the rectangle the capture path measures and crops.
              Center(
                child: CameraPreview(
                  controller,
                  key: _previewKey,
                  child: const CustomPaint(painter: _GuidePainter()),
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            children: [
              const Text(
                'Center the signature inside the frame',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.onDarkTextMuted,
                ),
              ),
              const SizedBox(height: 14),
              GestureDetector(
                key: const ValueKey('camera-shutter'),
                onTap: _busy ? null : _capture,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 4),
                  ),
                  child: Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _busy ? Colors.white54 : Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Cropped result: accept the framed region or retake
  // -------------------------------------------------------------------------

  Widget _buildReview() {
    final Uint8List? photo = _photo;
    final Uint8List? cropped = _cropped;
    if (photo == null ||
        cropped == null ||
        _photoW == 0 ||
        _photoH == 0 ||
        _cropW == 0 ||
        _cropH == 0) {
      return const SizedBox.shrink();
    }

    const TextStyle caption = TextStyle(
      fontSize: 12,
      letterSpacing: 0.2,
      color: AppColors.onDarkTextFaint,
    );

    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text(
            'Only the framed area was saved. Check the crop, then accept '
            'it or retake the photo.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.onDarkTextMuted),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                const Text('ORIGINAL PHOTO · FRAMED AREA', style: caption),
                const SizedBox(height: 6),
                Expanded(
                  flex: 4,
                  child: Center(
                    // A repaint boundary so a test can lift exactly what
                    // the user sees — photo plus framed rectangle — out of
                    // the widget tree.
                    child: RepaintBoundary(
                      key: const ValueKey('original-with-guide'),
                      child: AspectRatio(
                        aspectRatio: _photoW / _photoH,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(
                              photo,
                              fit: BoxFit.fill,
                              errorBuilder: (_, _, _) => const ColoredBox(
                                color: Colors.black12,
                              ),
                            ),
                            CustomPaint(painter: _QuadPainter(_quad)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('CROPPED RESULT', style: caption),
                const SizedBox(height: 6),
                Expanded(
                  flex: 5,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: _cropW / _cropH,
                      child: Image.memory(
                        cropped,
                        fit: BoxFit.contain,
                        key: const ValueKey('cropped-preview'),
                        errorBuilder: (_, _, _) => const ColoredBox(
                          color: Colors.black12,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '$_cropW × $_cropH px',
                  key: const ValueKey('cropped-dimensions'),
                  style: caption,
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: SecondaryButton(
                      key: const ValueKey('retake-from-review'),
                      label: 'Retake photo',
                      icon: Icons.photo_camera_outlined,
                      onPressed: _busy ? null : _retake,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SecondaryButton(
                      key: const ValueKey('adjust-crop'),
                      label: 'Adjust crop',
                      icon: Icons.crop_rounded,
                      onPressed: _busy
                          ? null
                          : () => setState(() => _stage = _Stage.editing),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              PrimaryButton(
                key: const ValueKey('accept-crop'),
                label: 'Process signature',
                icon: Icons.auto_fix_high_rounded,
                onPressed: _busy ? null : _acceptCrop,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Crop editor
  // -------------------------------------------------------------------------

  Widget _buildEditor() {
    final Uint8List? photo = _photo;
    if (photo == null || _photoW == 0 || _photoH == 0) {
      return const SizedBox.shrink();
    }

    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text(
            'Drag the corners onto the signature, then process the photo.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.onDarkTextMuted),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final double maxW = constraints.maxWidth;
              final double maxH = constraints.maxHeight;
              double boxW = maxW;
              double boxH = boxW * _photoH / _photoW;
              if (boxH > maxH) {
                boxH = maxH;
                boxW = boxH * _photoW / _photoH;
              }
              final double left = (maxW - boxW) / 2;
              final double top = (maxH - boxH) / 2;

              return Stack(
                children: [
                  Positioned(
                    left: left,
                    top: top,
                    width: boxW,
                    height: boxH,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: Image.memory(
                            photo,
                            fit: BoxFit.fill,
                            key: const ValueKey('photo-under-edit'),
                          ),
                        ),
                        Positioned.fill(
                          child: CustomPaint(painter: _QuadPainter(_quad)),
                        ),
                        _cornerHandle(0, boxW, boxH),
                        _cornerHandle(1, boxW, boxH),
                        _cornerHandle(2, boxW, boxH),
                        _cornerHandle(3, boxW, boxH),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: SecondaryButton(
                      key: const ValueKey('rotate-photo'),
                      label: 'Rotate',
                      icon: Icons.rotate_90_degrees_cw_rounded,
                      onPressed: _busy ? null : _rotate,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SecondaryButton(
                      key: const ValueKey('flip-photo'),
                      label: 'Flip',
                      icon: Icons.flip_rounded,
                      onPressed: _busy ? null : _flip,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SecondaryButton(
                      key: const ValueKey('reset-crop'),
                      label: 'Reset',
                      icon: Icons.refresh_rounded,
                      onPressed: _busy ? null : _resetQuad,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SecondaryButton(
                      key: const ValueKey('retake-photo'),
                      label: 'Retake photo',
                      icon: Icons.photo_camera_outlined,
                      onPressed: _busy ? null : _retake,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PrimaryButton(
                      key: const ValueKey('process-signature'),
                      label: 'Process signature',
                      icon: Icons.auto_fix_high_rounded,
                      onPressed: _busy ? null : _processEditedPhoto,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  static const double _handleSize = 36;

  Widget _cornerHandle(int index, double boxW, double boxH) {
    final QuadPoint point = switch (index) {
      0 => _quad.topLeft,
      1 => _quad.topRight,
      2 => _quad.bottomRight,
      _ => _quad.bottomLeft,
    };
    return Positioned(
      left: point.x * boxW - _handleSize / 2,
      top: point.y * boxH - _handleSize / 2,
      child: GestureDetector(
        key: ValueKey('quad-handle-$index'),
        onPanUpdate: (details) => _moveCorner(
          index,
          details.delta.dx / boxW,
          details.delta.dy / boxH,
        ),
        child: Container(
          width: _handleSize,
          height: _handleSize,
          alignment: Alignment.center,
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(color: AppColors.accentCyan, width: 3),
              boxShadow: const [
                BoxShadow(color: Colors.black45, blurRadius: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _moveCorner(int index, double dx, double dy) {
    double tlX = _quad.topLeft.x;
    double tlY = _quad.topLeft.y;
    double trX = _quad.topRight.x;
    double trY = _quad.topRight.y;
    double brX = _quad.bottomRight.x;
    double brY = _quad.bottomRight.y;
    double blX = _quad.bottomLeft.x;
    double blY = _quad.bottomLeft.y;

    double x = switch (index) { 0 => tlX, 1 => trX, 2 => brX, _ => blX };
    double y = switch (index) { 0 => tlY, 1 => trY, 2 => brY, _ => blY };
    x = (x + dx).clamp(0.0, 1.0);
    y = (y + dy).clamp(0.0, 1.0);

    switch (index) {
      case 0:
        tlX = x;
        tlY = y;
      case 1:
        trX = x;
        trY = y;
      case 2:
        brX = x;
        brY = y;
      default:
        blX = x;
        blY = y;
    }

    final SignatureQuad next = SignatureQuad(
      topLeft: QuadPoint(tlX, tlY),
      topRight: QuadPoint(trX, trY),
      bottomRight: QuadPoint(brX, brY),
      bottomLeft: QuadPoint(blX, blY),
    );
    if (_quadArea(next) < 0.03) return;
    setState(() => _quad = next);
  }

  double _quadArea(SignatureQuad quad) {
    final List<QuadPoint> points = <QuadPoint>[
      quad.topLeft,
      quad.topRight,
      quad.bottomRight,
      quad.bottomLeft,
    ];
    double sum = 0;
    for (int i = 0; i < 4; i++) {
      final QuadPoint current = points[i];
      final QuadPoint following = points[(i + 1) % 4];
      sum += current.x * following.y - following.x * current.y;
    }
    return sum.abs() / 2;
  }

  // -------------------------------------------------------------------------
  // Result preview (light screen, matches draw/upload)
  // -------------------------------------------------------------------------

  Widget _buildPreview() {
    final ProcessedCapture? processed = _processed;
    if (processed == null) return const SizedBox.shrink();

    return Scaffold(
      appBar: AppBar(title: const Text('Scanned Signature')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const Text(
              'The photo was cleaned up: background brightened, contrast '
              'balanced and margins trimmed. Nothing leaves this device.',
              style: TextStyle(
                fontSize: 14.5,
                height: 1.55,
                color: AppColors.secondaryText,
              ),
            ),
            const SizedBox(height: 14),
            SignaturePreviewCard(
              image: Image.memory(
                processed.png,
                fit: BoxFit.contain,
                key: const ValueKey('processed-preview'),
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
                      'This result could not be displayed.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              footer: const Row(
                children: [
                  StatusChip(label: 'Ready', color: AppColors.success),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Photo scan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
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
                    key: const ValueKey('retake-from-preview'),
                    label: 'Retake photo',
                    icon: Icons.photo_camera_outlined,
                    onPressed: _retake,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SecondaryButton(
                    key: const ValueKey('crop-again'),
                    label: 'Crop again',
                    icon: Icons.crop_rounded,
                    onPressed: _cropAgain,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            PrimaryButton(
              key: const ValueKey('use-scanned-signature'),
              label: 'Use this signature',
              icon: Icons.check_rounded,
              onPressed: _useSignature,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Status view for permission / failure states (dark background)
// ---------------------------------------------------------------------------

class _StatusView extends StatelessWidget {
  const _StatusView({
    required this.icon,
    required this.title,
    required this.message,
    required this.retryLabel,
    required this.retryKey,
    required this.onRetry,
    required this.secondaryLabel,
    required this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String message;
  final String retryLabel;
  final Key retryKey;
  final VoidCallback onRetry;
  final String secondaryLabel;
  final VoidCallback onSecondary;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 34, color: AppColors.accentCyan),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.onDarkText,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.55,
                color: AppColors.onDarkTextMuted,
              ),
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              key: retryKey,
              label: retryLabel,
              onPressed: onRetry,
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: onSecondary,
              child: Text(
                secondaryLabel,
                style: const TextStyle(color: AppColors.onDarkTextMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Painters
// ---------------------------------------------------------------------------

/// Dimmed live preview with a signature frame, corner brackets and a
/// faint baseline so the user knows where the signature should sit.
///
/// The frame itself comes from [guideFrame] — the very same function the
/// capture path measures — so the painted rectangle and the cropped
/// rectangle can never drift apart.
class _GuidePainter extends CustomPainter {
  const _GuidePainter();

  static Rect _frame(Size size) {
    final CropBox box = guideFrame(size.width, size.height);
    return Rect.fromLTRB(box.left, box.top, box.right, box.bottom);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Rect frame = _frame(size);
    final Paint dim = Paint()..color = Colors.black.withValues(alpha: 0.45);

    canvas.drawRect(Rect.fromLTRB(0, 0, size.width, frame.top), dim);
    canvas.drawRect(
      Rect.fromLTRB(0, frame.bottom, size.width, size.height),
      dim,
    );
    canvas.drawRect(Rect.fromLTRB(0, frame.top, frame.left, frame.bottom), dim);
    canvas.drawRect(
      Rect.fromLTRB(frame.right, frame.top, size.width, frame.bottom),
      dim,
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(12)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white38,
    );

    // Faint baseline the signature sits on.
    canvas.drawLine(
      Offset(frame.left + 16, frame.bottom - frame.height * 0.28),
      Offset(frame.right - 16, frame.bottom - frame.height * 0.28),
      Paint()
        ..strokeWidth = 1.2
        ..color = Colors.white24,
    );

    // Corner brackets.
    final Paint bracket = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = AppColors.accentCyan;
    const double length = 22;
    final List<(Offset corner, double sx, double sy)> corners = <
      (Offset, double, double)
    >[
      (Offset(frame.left, frame.top), 1, 1),
      (Offset(frame.right, frame.top), -1, 1),
      (Offset(frame.right, frame.bottom), -1, -1),
      (Offset(frame.left, frame.bottom), 1, -1),
    ];
    for (final (Offset corner, double sx, double sy) in corners) {
      canvas.drawLine(
        corner,
        corner + Offset(length * sx, 0),
        bracket,
      );
      canvas.drawLine(
        corner,
        corner + Offset(0, length * sy),
        bracket,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GuidePainter oldDelegate) => false;
}

/// Dim outside the crop quad, draw its edges. Repaints on every corner
/// drag, so it stays a plain painter (no animated fields).
class _QuadPainter extends CustomPainter {
  const _QuadPainter(this.quad);

  final SignatureQuad quad;

  @override
  void paint(Canvas canvas, Size size) {
    final Path quadPath = Path()
      ..moveTo(quad.topLeft.x * size.width, quad.topLeft.y * size.height)
      ..lineTo(quad.topRight.x * size.width, quad.topRight.y * size.height)
      ..lineTo(
        quad.bottomRight.x * size.width,
        quad.bottomRight.y * size.height,
      )
      ..lineTo(
        quad.bottomLeft.x * size.width,
        quad.bottomLeft.y * size.height,
      )
      ..close();

    final Path dimPath = Path()
      ..addRect(Offset.zero & size)
      ..addPath(quadPath, Offset.zero)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      dimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.5),
    );

    final Paint edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round
      ..color = AppColors.accentCyan;
    canvas.drawPath(quadPath, edge);
  }

  @override
  bool shouldRepaint(covariant _QuadPainter oldDelegate) =>
      oldDelegate.quad != quad;
}

// ---------------------------------------------------------------------------
// Isolate entry points
//
// These must stay top-level: closures created inside the State class capture
// `this`, and the State (holding the CameraController with its pending
// futures) cannot be sent across an isolate port.
// ---------------------------------------------------------------------------

/// Bakes EXIF orientation (when present), stands an untagged capture
/// upright, measures it and cuts the framed region out of the
/// full-resolution photo — a single isolate round-trip for both the
/// untouched photo and the cropped copy.
Future<
  ({
    Uint8List photo,
    int photoWidth,
    int photoHeight,
    Uint8List crop,
    int cropWidth,
    int cropHeight,
  })
>
_cropCapture(
  Uint8List bytes,
  CropBox guide,
  double previewWidth,
  double previewHeight,
  int rotationDegrees,
) =>
    Isolate.run(
      () => SignatureProcessor.cropToGuide(
        bytes,
        guide: guide,
        previewWidth: previewWidth,
        previewHeight: previewHeight,
        rotationDegrees: rotationDegrees,
      ),
    );

Future<Uint8List> _transformPhoto(
  Uint8List bytes, {
  int rotationDegrees = 0,
  bool flipHorizontal = false,
}) =>
    Isolate.run(
      () => SignatureProcessor.transform(
        bytes,
        rotationDegrees: rotationDegrees,
        flipHorizontal: flipHorizontal,
      ),
    );

Future<ProcessedCapture> _processPhoto(Uint8List bytes, SignatureQuad quad) =>
    Isolate.run(() => SignatureProcessor.process(bytes, quad: quad));
