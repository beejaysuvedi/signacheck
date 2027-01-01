import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../models/captured_signature.dart';
import '../services/app_analytics.dart';
import '../services/signature_session.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../widgets/buttons.dart';
import '../widgets/section_header.dart';
import '../widgets/signature_preview_card.dart';
import '../widgets/status_chip.dart';
import '../widgets/surface_card.dart';

/// Draw Signature screen: a touch canvas with Undo / Clear / Save actions.
///
/// Saving rasterises the strokes through a [RepaintBoundary] into a PNG with
/// a transparent background and hands the bytes to [SignatureSession].
class DrawSignatureScreen extends StatefulWidget {
  const DrawSignatureScreen({super.key});

  @override
  State<DrawSignatureScreen> createState() => _DrawSignatureScreenState();
}

class _DrawSignatureScreenState extends State<DrawSignatureScreen> {
  final GlobalKey _canvasKey = GlobalKey();

  /// Committed strokes; each stroke is the list of points of one gesture.
  final List<List<Offset>> _strokes = <List<Offset>>[];

  /// The stroke currently being drawn (not committed yet).
  List<Offset>? _currentStroke;

  int? _activePointer;
  Uint8List? _savedPng;
  bool _saving = false;

  bool get _isEmpty => _strokes.isEmpty && _currentStroke == null;

  // -------------------------------------------------------------------------
  // Drawing
  // -------------------------------------------------------------------------

  void _onPointerDown(PointerDownEvent event) {
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    setState(() {
      _currentStroke = <Offset>[event.localPosition];
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer || _currentStroke == null) return;
    setState(() => _currentStroke!.add(event.localPosition));
  }

  void _onPointerEnd(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    final List<Offset>? stroke = _currentStroke;
    _currentStroke = null;
    if (stroke == null || stroke.isEmpty) return;
    setState(() => _strokes.add(stroke));
  }

  void _undo() {
    if (_strokes.isEmpty) return;
    setState(() => _strokes.removeLast());
  }

  void _clear() {
    setState(() {
      _strokes.clear();
      _currentStroke = null;
      _activePointer = null;
      _savedPng = null;
    });
    SignatureSession.clear(SignatureSource.drawn);
  }

  // -------------------------------------------------------------------------
  // Capture
  // -------------------------------------------------------------------------

  Future<void> _saveSignature() async {
    if (_isEmpty || _saving) return;
    setState(() => _saving = true);

    try {
      final RenderRepaintBoundary boundary =
          _canvasKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      final double ratio = MediaQuery.devicePixelRatioOf(context);
      final ui.Image image = await boundary.toImage(pixelRatio: ratio);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();

      if (data == null) {
        throw StateError('PNG encoding failed');
      }

      final Uint8List bytes = data.buffer.asUint8List();
      if (!mounted) return;

      setState(() {
        _savedPng = bytes;
        _saving = false;
      });
      SignatureSession.capture(
        CapturedSignature(
          bytes: bytes,
          source: SignatureSource.drawn,
          capturedAt: DateTime.now(),
        ),
      );
      unawaited(AppAnalytics.signatureDrawn());
      _showMessage('Signature captured');
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('Could not capture the signature. Please try again.');
    }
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
      appBar: AppBar(title: const Text('Draw Signature')),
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
              'Draw your signature inside the frame using your finger. '
              'Undo or Clear anything before saving.',
              style: TextStyle(
                fontSize: 14.5,
                height: 1.55,
                color: AppColors.secondaryText,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 260,
              child: SurfaceCard(
                padding: const EdgeInsets.all(12),
                child: Listener(
                  key: const ValueKey<String>('signature-canvas'),
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _onPointerDown,
                  onPointerMove: _onPointerMove,
                  onPointerUp: _onPointerEnd,
                  onPointerCancel: _onPointerEnd,
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // Claims every pointer on the canvas so the ListView
                    // behind it never scrolls while the user is drawing.
                    gestures: <Type, GestureRecognizerFactory>{
                      EagerGestureRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                            EagerGestureRecognizer
                          >(
                            () => EagerGestureRecognizer(),
                            (EagerGestureRecognizer instance) {},
                          ),
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Signature baseline (kept outside the
                        // RepaintBoundary so it is not captured).
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 42,
                          child: Container(
                            height: 1.4,
                            color: AppColors.border,
                          ),
                        ),
                        Positioned(
                          left: 18,
                          bottom: 26,
                          child: Text(
                            '✕',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.secondaryText
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                        ),
                        // Strokes — transparent background so the captured
                        // PNG contains the signature only.
                        RepaintBoundary(
                          key: _canvasKey,
                          child: CustomPaint(
                            painter: _StrokePainter(
                              strokes: _strokes,
                              currentStroke: _currentStroke,
                            ),
                          ),
                        ),
                        if (_isEmpty)
                          const Center(
                            child: IgnorePointer(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Sign here',
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.secondaryText,
                                    ),
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    'Draw with your finger',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.secondaryText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: 'Undo',
                    icon: Icons.undo_rounded,
                    onPressed: _strokes.isEmpty ? null : _undo,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SecondaryButton(
                    label: 'Clear',
                    icon: Icons.delete_outline_rounded,
                    onPressed: _isEmpty ? null : _clear,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            PrimaryButton(
              label: 'Save Signature',
              icon: Icons.check_rounded,
              loading: _saving,
              onPressed: _isEmpty ? null : _saveSignature,
            ),
            if (_savedPng != null) ...[
              const SizedBox(height: 22),
              const SectionHeader(title: 'Captured signature'),
              SignaturePreviewCard(
                image: Image.memory(_savedPng!, fit: BoxFit.contain),
                footer: const Row(
                  children: [
                    StatusChip(label: 'Captured', color: AppColors.success),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'PNG  ·  transparent background',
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
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Painter
// ---------------------------------------------------------------------------

/// Renders committed strokes plus the live stroke with round, smoothed
/// (mid-point quadratic) segments.
class _StrokePainter extends CustomPainter {
  const _StrokePainter({
    required this.strokes,
    required this.currentStroke,
  });

  final List<List<Offset>> strokes;
  final List<Offset>? currentStroke;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = AppColors.primaryNavy
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final List<Offset> stroke in strokes) {
      _paintStroke(canvas, stroke, paint);
    }
    if (currentStroke != null && currentStroke!.isNotEmpty) {
      _paintStroke(canvas, currentStroke!, paint);
    }
  }

  void _paintStroke(Canvas canvas, List<Offset> points, Paint paint) {
    paint.style = PaintingStyle.stroke;

    if (points.length == 1) {
      // A lone tap still leaves a dot.
      canvas.drawCircle(
        points.first,
        paint.strokeWidth / 2,
        paint..style = PaintingStyle.fill,
      );
      return;
    }

    final Path path = Path()..moveTo(points.first.dx, points.first.dy);

    if (points.length == 2) {
      path.lineTo(points[1].dx, points[1].dy);
    } else {
      // Mid-point quadratic smoothing for a natural pen feel.
      for (int i = 1; i < points.length - 1; i++) {
        final Offset mid = Offset(
          (points[i].dx + points[i + 1].dx) / 2,
          (points[i].dy + points[i + 1].dy) / 2,
        );
        path.quadraticBezierTo(
          points[i].dx,
          points[i].dy,
          mid.dx,
          mid.dy,
        );
      }
      path.lineTo(points.last.dx, points.last.dy);
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_StrokePainter oldDelegate) => true;
}
