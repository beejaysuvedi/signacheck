/// Geometry behind the scan guide: the rectangle drawn over the live camera
/// preview and the rectangle of the original photo it corresponds to.
///
/// Everything here is plain Dart on purpose — no `dart:ui` — because the
/// same numbers are needed in three places: the painter that draws the
/// guide, the UI thread that presets the crop editor, and the background
/// isolate that decodes and cuts the full-resolution capture. Plain fields
/// cross an isolate port unchanged.
library;

import 'dart:math' as math;

/// A rectangle in plain numbers, so it can be painted, normalised and sent
/// to an isolate without converting between representations.
///
/// The unit depends on the caller: preview pixels for [guideFrame],
/// photo pixels for the result of [photoCropRect].
class CropBox {
  const CropBox(this.left, this.top, this.right, this.bottom);

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => right - left;
  double get height => bottom - top;

  @override
  String toString() =>
      'CropBox(${left.toStringAsFixed(1)}, ${top.toStringAsFixed(1)}, '
      '${right.toStringAsFixed(1)}, ${bottom.toStringAsFixed(1)})';
}

/// Width-over-height ratio of the framing rectangle: a signature is
/// written across a page, so the box is roughly three times wider than
/// tall.
const double guideAspect = 3.1;

/// The framing rectangle of the live guide, in camera-preview coordinates.
///
/// This is the single source of truth for "the rectangle": the painter
/// draws exactly this box and the capture path crops exactly this box, so
/// the guide can never be decorative — what the user frames is what gets
/// saved.
///
/// The box keeps [guideAspect], is centred in the preview and is shrunk
/// until it fits, so it stays inside the preview on any screen, in portrait
/// or landscape.
CropBox guideFrame(double previewWidth, double previewHeight) {
  if (previewWidth <= 0 || previewHeight <= 0) {
    return const CropBox(0, 0, 0, 0);
  }

  // 86% of the preview, but never taller than 70% of it: on a very wide
  // preview (landscape phone, split screen) the fixed ratio would
  // otherwise push the box past the top and bottom edges.
  double width = previewWidth * 0.86;
  final double maxHeight = previewHeight * 0.7;
  if (width / guideAspect > maxHeight) {
    width = maxHeight * guideAspect;
  }
  final double height = width / guideAspect;

  return CropBox(
    (previewWidth - width) / 2,
    (previewHeight - height) / 2,
    (previewWidth + width) / 2,
    (previewHeight + height) / 2,
  );
}

/// Maps the guide box from camera-preview coordinates onto the original
/// photo, in photo pixels.
///
/// Three differences between what the user sees and what the camera saves
/// are corrected, in order:
///
///  1. **Letterboxing.** The preview widget paints a rectangle inside the
///     area it is laid out in; only the part of the guide that lies on the
///     preview has photo pixels behind it.
///  2. **Scaling.** The preview is a few hundred logical pixels wide, the
///     photo thousands of real pixels — the guide is normalised to the
///     preview before it is scaled up.
///  3. **Aspect ratio.** Preview and photo are two centred views of the
///     same scene taken through the same lens. They share the sensor's
///     horizontal field of view (an aspect difference is a centred crop of
///     whichever stream is taller), so horizontal coordinates map straight
///     across and only the vertical ones move, pulled towards the centre
///     by the ratio of the two aspect ratios. That keeps the crop aligned
///     with the guide no matter which of the two is the wider image.
///
/// The result is fractional and clamped to the image; [cropPixels] turns it
/// into integers. Nothing is ever rescaled: a crop keeps the pixels it
/// cuts out exactly as they are, so the signature's proportions cannot
/// change.
CropBox photoCropRect({
  required CropBox guide,
  required double previewWidth,
  required double previewHeight,
  required int imageWidth,
  required int imageHeight,
}) {
  final CropBox full = CropBox(0, 0, imageWidth.toDouble(), imageHeight.toDouble());
  if (previewWidth <= 0 ||
      previewHeight <= 0 ||
      imageWidth <= 0 ||
      imageHeight <= 0) {
    return full;
  }

  // 1. The letterbox around the preview holds no image data.
  final double left = guide.left.clamp(0.0, previewWidth);
  final double right = guide.right.clamp(0.0, previewWidth);
  final double top = guide.top.clamp(0.0, previewHeight);
  final double bottom = guide.bottom.clamp(0.0, previewHeight);
  if (right <= left || bottom <= top) {
    return full;
  }

  // 2. Normalise to the preview.
  final double u0 = left / previewWidth;
  final double u1 = right / previewWidth;
  final double v0 = top / previewHeight;
  final double v1 = bottom / previewHeight;

  // 3. Preview aspect against photo aspect, around the centre.
  final double previewAspect = previewWidth / previewHeight;
  final double photoAspect = imageWidth / imageHeight;
  final double vScale = photoAspect / previewAspect;
  final double w0 = 0.5 + (v0 - 0.5) * vScale;
  final double w1 = 0.5 + (v1 - 0.5) * vScale;

  return CropBox(
    (u0 * imageWidth).clamp(0.0, imageWidth.toDouble()),
    (w0 * imageHeight).clamp(0.0, imageHeight.toDouble()),
    (u1 * imageWidth).clamp(0.0, imageWidth.toDouble()),
    (w1 * imageHeight).clamp(0.0, imageHeight.toDouble()),
  );
}

/// Integer pixel box for [photoCropRect]: rounded outwards so ink sitting
/// on the frame edge is never clipped, clamped to the image and never
/// smaller than one pixel.
({int left, int top, int width, int height}) cropPixels(
  CropBox box,
  int imageWidth,
  int imageHeight,
) {
  int left = box.left.floor();
  int top = box.top.floor();
  int right = box.right.ceil();
  int bottom = box.bottom.ceil();

  left = math.min(math.max(left, 0), imageWidth);
  top = math.min(math.max(top, 0), imageHeight);
  right = math.min(math.max(right, 0), imageWidth);
  bottom = math.min(math.max(bottom, 0), imageHeight);

  // Degenerate (a frame thinner than one pixel): keep one pixel rather
  // than produce an empty image.
  if (right <= left) {
    left = math.min(math.max(left, 0), imageWidth - 1);
    right = math.min(left + 1, imageWidth);
  }
  if (bottom <= top) {
    top = math.min(math.max(top, 0), imageHeight - 1);
    bottom = math.min(top + 1, imageHeight);
  }

  return (left: left, top: top, width: right - left, height: bottom - top);
}

/// Whether a capture still lies on its side next to the preview.
///
/// Both show the same scene, so one being portrait while the other is
/// landscape can only mean the JPEG was stored without — or with wrong —
/// EXIF orientation. Only clear cases count: the two aspects must fall on
/// opposite sides of 1 with room to spare, so a merely different aspect
/// ratio (4:3 against 16:9, both landscape) is never mistaken for a
/// rotation, and a near-square photo against a near-square preview is
/// left alone.
///
/// Returns false for degenerate input, so a missing measurement can never
/// trigger a rotation.
bool captureLooksRotated({
  required double previewAspect,
  required double photoAspect,
}) {
  if (previewAspect <= 0 || photoAspect <= 0) {
    return false;
  }
  final bool oppositeSides = (previewAspect < 1) != (photoAspect < 1);
  if (!oppositeSides) {
    return false;
  }
  final double lo = math.min(previewAspect, photoAspect);
  final double hi = math.max(previewAspect, photoAspect);
  return lo < 0.9 && hi > 1.1;
}

/// Clockwise degrees an untagged capture still needs to stand upright,
/// from the camera sensor's natural orientation and how the device is
/// held: the same `(sensorOrientation - deviceRotation + 360) % 360`
/// calculation Android's camera documentation uses for JPEG orientation,
/// where the device rotation is the display's Surface rotation in degrees.
///
/// Only ever applied when [captureLooksRotated] says the photo is on its
/// side — when EXIF is correct, this is a no-op.
int captureRotationDegrees({
  required int sensorOrientation,
  required int deviceOrientationDegrees,
}) =>
    (sensorOrientation - deviceOrientationDegrees + 360) % 360;
