using OpenCvSharp;
using OpenCvSharp.XImgProc;
using SignaCheck.Api.Imaging;

namespace SignaCheck.Api.Pipeline;

/// Measurements taken while normalising one image. Everything the quality
/// gate and the feedback service need is recorded here so no step has to
/// re-derive it (and so the numbers quoted to the user are the numbers the
/// gate actually used).
public sealed record QualityMetrics
{
    public int ImageWidth { get; init; }
    public int ImageHeight { get; init; }

    /// Ink bounding box inside the source frame.
    public int InkWidth { get; init; }
    public int InkHeight { get; init; }

    /// Ink pixels / frame pixels.
    public double InkRatio { get; init; }

    /// Ink pixels / ink-bbox pixels (how filled the box is).
    public double Coverage { get; init; }

    /// Variance of the Laplacian of the flattened image (blur indicator).
    public double BlurVariance { get; init; }

    /// Mean background luminance minus mean ink luminance.
    public double Contrast { get; init; }

    /// Std-dev of the original luminance over background pixels.
    public double BackgroundStdDev { get; init; }

    /// Std-dev over the 4% border ring — shadows and vignetting live here.
    public double BorderStdDev { get; init; }

    /// Median stroke width in source pixels.
    public double StrokeWidth { get; init; }

    /// Ink bounding box touches the frame edge (possible cropping).
    public bool TouchesBorder { get; init; }

    /// True when the image was light-ink-on-dark and had to be inverted.
    public bool PolarityFlipped { get; init; }

    /// Degrees of deskew actually applied (0 when left untouched).
    public double DeskewDegrees { get; init; }

    /// Dominant stroke slant after deskew, degrees (negative = left).
    public double SlantDegrees { get; init; }
}

/// One image after the Step 3 pipeline. Mats are owned by this object.
public sealed class NormalizedSignature : IDisposable
{
    /// Comparison canvas (wide, like a signature line). The fit gives
    /// every capture the same ink radius and leaves enough room around it
    /// that a ±12° alignment rotation plus a few pixels of shift cannot
    /// clip the strokes off the edge.
    public const int CanvasWidth = 720;
    public const int CanvasHeight = 360;

    public Mat Flat { get; init; } = null!;
    public Mat Binary { get; init; } = null!;

    public Rect InkBox { get; init; }

    /// Deskewed crop of [Binary] around [InkBox].
    public Mat Crop { get; init; } = null!;

    /// Aspect-preserving fit of [Crop] onto the canvas (never stretched).
    public Mat Canvas { get; init; } = null!;

    /// Thinned [Canvas] (Zhang-Suen via OpenCV XImgProc).
    public Mat Skeleton { get; init; } = null!;

    public QualityMetrics Quality { get; init; } = null!;

    public int ComponentCount { get; init; }

    public double Aspect => InkBox.Height > 0 ? (double)InkBox.Width / InkBox.Height : 0;

    /// Stroke width relative to ink height so scans at any resolution
    /// compare against each other.
    public double StrokeWidthRelative =>
        Quality.InkHeight > 0 ? Quality.StrokeWidth / Quality.InkHeight : 0;

    public void Dispose()
    {
        Flat.Dispose();
        Binary.Dispose();
        Crop.Dispose();
        Canvas.Dispose();
        Skeleton.Dispose();
    }
}

/// Step 3 — identical normalisation for both images:
/// EXIF (done by [ImageLoader]) → alpha on white → background flattening →
/// noise reduction → canonical resample to [CanonicalInkRadius] →
/// adaptive threshold with polarity detection →
/// connected-component cleanup → contour crop → deskew → area-keyed
/// fit (pad, don't stretch) → skeleton thinning. Stroke width is measured
/// at the canonical resolution and mapped back to source pixels.
/// </summary>
public sealed class SignatureNormalizer
{
    /// Below this share of ink pixels the image has no usable signature.
    public const double MinInkRatio = 0.0004;

    /// Adaptive threshold flips to the other polarity past this ink share.
    private const double MaxInkRatio = 0.45;

    /// Capture tilt above this is a rotated scan, not handwriting slant.
    public const double DeskewThresholdDegrees = 25.0;

    /// Root-mean-square ink radius (px) every image is resampled to
    /// before measurement (see [ResampleToCanonical]) — measured on the
    /// reference real sample.
    ///
    /// A radius, not the ink-box height and not the ink AREA: it is a
    /// LENGTH, so a 2x scan measures exactly 2x, and it does not move
    /// when a capture is rotated (a −7° copy of the reference reads
    /// 223.6 against 223.7) — while the box height grows 455 → 507 and
    /// the area is dragged around by how thick the threshold happens to
    /// draw the strokes (the 2x scan reads 15% less ink, so the area
    /// rule over-scaled it and cost G03 its shape score).
    public const double CanonicalInkRadius = 224;

    /// RMS ink radius the shared-canvas fit aims for: the reference
    /// sample's radius at the scale it has always been rendered at, so
    /// the fit keys off the same rotation-invariant measure as the
    /// resample and every capture lands on the canvas at one scale.
    public const double CanvasInkRadius = 106;

    /// Rotation the canvas fit must survive: the alignment search in
    /// [SignatureScorer] rotates a canvas by up to ±10° (+1° refinement).
    private const double AlignmentRotationDegrees = 12.0;

    public NormalizedSignature Normalize(DecodedImage image)
    {
        Mat gray = image.Gray;
        int width = gray.Width;
        int height = gray.Height;

        // --- background estimate + polarity -------------------------------
        Mat background = EstimateBackground(gray);
        bool flipped = DetectAndApplyPolarity(gray, background);
        if (flipped)
        {
            background.Dispose();
            background = EstimateBackground(gray);
        }

        // --- flatten illumination ----------------------------------------
        Mat flat = Flatten(gray, background);
        background.Dispose();

        // --- noise reduction ---------------------------------------------
        Mat smooth = new Mat();
        Cv2.GaussianBlur(flat, smooth, new Size(3, 3), 0);

        // --- canonical measurement resolution ----------------------------
        double toSource = ResampleToCanonical(ref smooth);

        // --- adaptive threshold (+ Otsu fallback) ------------------------
        Mat binary = AdaptiveInkMask(smooth, 0, out int block);
        double strokeWidth = MeasureStrokeWidth(binary);

        // The local window must be wider than the strokes: otherwise the
        // inside of a thick pen falls within C of the local mean and reads
        // as background, leaving a hollow stroke. Re-threshold until the
        // window covers the measured stroke width (bounded, monotonic).
        for (int pass = 0; pass < 3; pass++)
        {
            int wanted = StrokeAwareBlock(smooth, strokeWidth);
            if (wanted <= block)
            {
                break;
            }

            binary.Dispose();
            binary = AdaptiveInkMask(smooth, strokeWidth, out block);
            strokeWidth = MeasureStrokeWidth(binary);
        }

        // --- connected-component noise removal + contour crop -------------
        var cleaned = CleanComponents(
            binary, strokeWidth, out int components, out Rect significantBox);
        binary.Dispose();
        binary = cleaned;

        int inkPixels = Cv2.CountNonZero(binary);
        if (inkPixels <= 0 ||
            inkPixels < (long)smooth.Width * smooth.Height * MinInkRatio)
        {
            binary.Dispose();
            smooth.Dispose();
            flat.Dispose();
            throw new ImageLoadException(
                ImageLoadError.Blank, "A signature image has no visible ink.");
        }

        // The crop box comes from the *significant* components only, so a
        // few scanner specks at the frame edge cannot blow the crop up to
        // the whole photo. It is padded against the mask's own size: after
        // ResampleToCanonical the mask no longer matches the source
        // photo's dimensions, and clamping to those would cut outside the
        // Mat.
        Rect padded = Pad(significantBox, smooth.Width, smooth.Height, 0.02);
        Mat crop = SubMask(binary, padded);

        // --- deskew (only clearly rotated captures) ----------------------
        double slant = DominantAngle(crop);
        double deskewApplied = 0;
        Mat deskewed = crop;
        if (Math.Abs(slant) >= DeskewThresholdDegrees && crop.Width >= crop.Height)
        {
            // Rotating by +slant maps a stroke direction of `slant` back to
            // horizontal; the re-measurement is a safety net that rejects
            // the rotation when it made things worse.
            Mat candidate = RotateMask(crop, slant);
            double after = DominantAngle(candidate);
            if (Math.Abs(after) < 5)
            {
                deskewed = candidate;
                deskewApplied = slant;
                slant = after;
            }
            else
            {
                candidate.Dispose();
            }
        }

        Rect inkBox = Cv2.BoundingRect(deskewed);
        if (inkBox.Width <= 0 || inkBox.Height <= 0)
        {
            crop.Dispose();
            if (!ReferenceEquals(deskewed, crop))
            {
                deskewed.Dispose();
            }

            smooth.Dispose();
            flat.Dispose();
            binary.Dispose();
            throw new ImageLoadException(
                ImageLoadError.Blank, "A signature image has no visible ink.");
        }

        // --- metrics (crop is pre-deskew; flat is the full frame) ---------
        QualityMetrics metrics = Measure(
            image, flat, crop, binary, padded, significantBox,
            strokeWidth, flipped, deskewApplied, slant, toSource);

        // --- fit onto the shared canvas (aspect preserved, padded) --------
        Mat canvas = FitToCanvas(deskewed, inkBox);

        // --- skeleton -----------------------------------------------------
        var skeleton = new Mat();
        CvXImgProc.Thinning(canvas, skeleton, ThinningTypes.ZHANGSUEN);

        if (!ReferenceEquals(deskewed, crop))
        {
            crop.Dispose();
        }

        var result = new NormalizedSignature
        {
            Flat = flat,
            Binary = binary,
            InkBox = inkBox,
            Crop = deskewed,
            Canvas = canvas,
            Skeleton = skeleton,
            Quality = metrics,
            ComponentCount = components,
        };
        smooth.Dispose();
        return result;
    }

    /// Thresholding, stroke-width and component measurements all scale
    /// with resolution: the same signature captured at 2x fragments into
    /// more connected components and reads thicker strokes, which the
    /// scorer then mistakes for a different writing instrument or a
    /// broken-up signature (and a rotation changes the ink-box height,
    /// which made the height-bound resample and canvas fit render the two
    /// sides at different scales). Every image is therefore resampled so
    /// its ink has an RMS radius of [CanonicalInkRadius] before
    /// measurement runs — scale and rotation copies of one signature then
    /// yield the same measurements and render on the shared canvas at one
    /// common scale.
    /// Returns the factor that maps canonical coordinates back to source
    /// coordinates (1 when no resample happened).
    private static double ResampleToCanonical(ref Mat smooth)
    {
        // Pass-0 ink at source resolution: the same component-cleaned
        // measurement every capture gets, so two captures of one
        // signature derive the same scale factor from it.
        using Mat probe = AdaptiveInkMask(smooth, 0, out _);
        double probeStroke = MeasureStrokeWidth(probe);
        using Mat cleaned = CleanComponents(probe, probeStroke, out _, out _);
        double radius = RmsRadius(cleaned);
        if (radius <= 0)
        {
            return 1.0;
        }

        // The radius is a length, so the factor is the plain ratio —
        // no sqrt (that would be the area rule).
        double factor = CanonicalInkRadius / radius;
        factor = Math.Clamp(factor, 1.0 / 32.0, 32.0);
        if (Math.Abs(factor - 1.0) <= 0.005)
        {
            return 1.0;
        }

        var resampled = new Mat();
        Cv2.Resize(
            smooth, resampled, new Size(0, 0), factor, factor,
            factor < 1 ? InterpolationFlags.Area : InterpolationFlags.Linear);
        smooth.Dispose();
        smooth = resampled;
        return 1.0 / factor;
    }

    // -------------------------------------------------------------------------
    // Steps
    // -------------------------------------------------------------------------

    /// Illumination estimate: downsample until strokes are thinner than
    /// the median window can see (thin strokes average away),
    /// median-filter, smooth, upsample. Cheap and stroke-proof — a
    /// full-resolution median big enough to ignore strokes would be far
    /// too slow.
    ///
    /// The divisor follows the stroke width because a fixed /8 stops
    /// being stroke-proof as resolution climbs: on a 2x scan the strokes
    /// are twice as wide in source pixels, survive the 9-px median and
    /// bleed into the background — which [Flatten] then subtracts along
    /// the strokes themselves, so the 2x capture read ~20% thinner
    /// strokes than the original and fragmented into extra components.
    /// At /16 the 2x scan's background is estimated at exactly the
    /// reference's resolution and the mask becomes scale-equivariant
    /// (verified by Step4EquivarianceProbeTests: without the flatten the
    /// 2x side already matched the original on every measure).
    private static Mat EstimateBackground(Mat gray)
    {
        double stroke = EstimateInkStroke(gray);
        int divisor = 8;
        while (divisor < 64 && stroke >= 4 * divisor)
        {
            divisor *= 2;
        }

        int w = Math.Max(8, gray.Width / divisor);
        int h = Math.Max(8, gray.Height / divisor);
        using var small = new Mat();
        Cv2.Resize(gray, small, new Size(w, h), 0, 0, InterpolationFlags.Linear);
        using var filtered = new Mat();
        Cv2.MedianBlur(small, filtered, 9);
        var background = new Mat();
        Cv2.GaussianBlur(filtered, background, new Size(5, 5), 0);
        Cv2.Resize(background, background, gray.Size(), 0, 0, InterpolationFlags.Linear);
        return background;
    }

    /// Stroke width of the raw capture, measured before any background
    /// estimate exists: Otsu splits the frame into two classes and the
    /// signature is always the thinner of them — the minority class when
    /// the ink is dark, the majority's complement when the capture is
    /// light-on-dark — so the minimum of the two distance-transform
    /// percentiles is the stroke either way.
    private static double EstimateInkStroke(Mat gray)
    {
        using var bright = new Mat();
        Cv2.Threshold(gray, bright, 0, 255, ThresholdTypes.Binary | ThresholdTypes.Otsu);
        using var dark = new Mat();
        Cv2.BitwiseNot(bright, dark);
        double stroke = Math.Min(
            MeasureStrokeWidth(bright), MeasureStrokeWidth(dark));
        return Math.Clamp(stroke, 1, 4096);
    }

    /// Light ink on a dark surface reads as "background is the ink"
    /// everywhere else. Signatures never cover most of a frame, so a
    /// brighter-than-background minority is the ink and the image is
    /// inverted once so the rest of the pipeline always sees dark ink.
    private static bool DetectAndApplyPolarity(Mat gray, Mat background)
    {
        const int delta = 12;
        using var darkerSource = new Mat();
        using var lighterSource = new Mat();
        using var darker = new Mat();
        using var lighter = new Mat();
        Cv2.Subtract(background, gray, darkerSource);
        Cv2.Subtract(gray, background, lighterSource);
        Cv2.Threshold(darkerSource, darker, delta, 255, ThresholdTypes.Binary);
        Cv2.Threshold(lighterSource, lighter, delta, 255, ThresholdTypes.Binary);

        long darkCount = Cv2.CountNonZero(darker);
        long lightCount = Cv2.CountNonZero(lighter);
        long total = (long)gray.Width * gray.Height;
        double lightShare = lightCount / (double)total;

        if (lightCount > darkCount * 1.25 &&
            lightShare >= 0.0005 &&
            lightShare <= MaxInkRatio)
        {
            Cv2.BitwiseNot(gray, gray);
            return true;
        }

        return false;
    }

    /// `flat = 255 + gray - background`: paper becomes 255, ink stays
    /// dark, shadows and vignetting are divided out.
    private static Mat Flatten(Mat gray, Mat background)
    {
        using var grayF = new Mat();
        using var bgF = new Mat();
        using var diff = new Mat();
        using var constant = new Mat(
            gray.Rows, gray.Cols, MatType.CV_32FC1, new Scalar(255.0));
        gray.ConvertTo(grayF, MatType.CV_32FC1);
        background.ConvertTo(bgF, MatType.CV_32FC1);
        Cv2.Subtract(grayF, bgF, diff);
        Cv2.Add(diff, constant, diff);

        var flat = new Mat();
        diff.ConvertTo(flat, MatType.CV_8UC1); // saturates at 0..255
        return flat;
    }

    /// Adaptive threshold (local mean, so a shadow gradient cannot hide
    /// strokes) with an Otsu fallback for images where the local mean is
    /// dominated by ink.
    /// Local-window size for the adaptive threshold: at least the usual
    /// fraction of the short side, and always wider than the pen stroke so
    /// the inside of a thick stroke stays ink.
    private static int StrokeAwareBlock(Mat smooth, double strokeWidth)
    {
        int minDim = Math.Min(smooth.Width, smooth.Height);
        int block = (int)(minDim / 15.0);
        if (block % 2 == 0)
        {
            block++;
        }

        block = Math.Clamp(block, 11, 51);

        int strokeBlock = (int)Math.Ceiling(3.0 * strokeWidth + 1);
        if (strokeBlock % 2 == 0)
        {
            strokeBlock++;
        }

        strokeBlock = Math.Clamp(strokeBlock, 11, 101);
        return Math.Max(block, strokeBlock);
    }

    /// Adaptive threshold (local mean, so a shadow gradient cannot hide
    /// strokes) with an Otsu fallback. [blockUsed] reports the window that
    /// produced the result, or int.MaxValue when the Otsu fallback took
    /// over (the window no longer applies).
    private static Mat AdaptiveInkMask(Mat smooth, double strokeHint, out int blockUsed)
    {
        int block = StrokeAwareBlock(smooth, strokeHint);
        blockUsed = block;

        var binary = new Mat();
        Cv2.AdaptiveThreshold(
            smooth, binary, 255, AdaptiveThresholdTypes.GaussianC,
            ThresholdTypes.BinaryInv, block, 8);

        double ratio = Cv2.CountNonZero(binary) / (double)((long)smooth.Width * smooth.Height);
        if (ratio > MaxInkRatio || ratio < MinInkRatio)
        {
            using var otsu = new Mat();
            double threshold = Cv2.Threshold(
                smooth, otsu, 0, 255, ThresholdTypes.Binary | ThresholdTypes.Otsu);
            Cv2.Threshold(smooth, binary, threshold, 255, ThresholdTypes.BinaryInv);
            ratio = Cv2.CountNonZero(binary) / (double)((long)smooth.Width * smooth.Height);
            if (ratio > MaxInkRatio)
            {
                Cv2.BitwiseNot(binary, binary);
            }

            blockUsed = int.MaxValue; // global threshold: no window to grow
        }

        return binary;
    }

    /// Median stroke width proxy: the 95th percentile of the distance
    /// transform (x2) sits close to the full stroke width, whereas the
    /// median sits at half of it.
    private static double MeasureStrokeWidth(Mat binary)
    {
        int ink = Cv2.CountNonZero(binary);
        if (ink == 0)
        {
            return 0;
        }

        using var distance = new Mat();
        Cv2.DistanceTransform(binary, distance, DistanceTypes.L2, DistanceTransformMasks.Mask3);

        distance.GetArray(out float[] dt);
        binary.GetArray(out byte[] mask);

        var histogram = new long[256];
        for (int i = 0; i < mask.Length; i++)
        {
            if (mask[i] == 0)
            {
                continue;
            }

            int width = (int)Math.Round(dt[i] * 2);
            histogram[Math.Clamp(width, 0, 255)]++;
        }

        // 99th percentile: wide strokes have few but non-negligible centre
        // pixels, so the tail catches them; the median would sit at half
        // the stroke width.
        long target = Math.Max(1, ink * 99 / 100);
        long running = 0;
        for (int i = 0; i < histogram.Length; i++)
        {
            running += histogram[i];
            if (running >= target)
            {
                return Math.Max(1, i);
            }
        }

        return 1;
    }

    /// Drops connected components much thinner than a pen stroke (scanner
    /// specks, dust) while keeping dots and short marks, and returns the
    /// bounding box of the *significant* components — the signature itself,
    /// without stray specks dragging the crop out to the frame edges.
    private static Mat CleanComponents(
        Mat binary, double strokeWidth, out int kept, out Rect significantBox)
    {
        using var labels = new Mat();
        int count = Cv2.ConnectedComponents(
            binary, labels, PixelConnectivity.Connectivity8, MatType.CV_32SC1);
        labels.GetArray(out int[] labelData);
        binary.GetArray(out byte[] source);

        var areas = new long[count];
        var minX = new int[count];
        var minY = new int[count];
        var maxX = new int[count];
        var maxY = new int[count];
        for (int i = 0; i < count; i++)
        {
            minX[i] = int.MaxValue;
            minY[i] = int.MaxValue;
            maxX[i] = -1;
            maxY[i] = -1;
        }

        int cols = binary.Cols;
        for (int i = 0; i < source.Length; i++)
        {
            if (source[i] == 0)
            {
                continue; // background (label 0/1) never counts as ink
            }

            int label = labelData[i];
            if (label <= 0)
            {
                continue;
            }

            areas[label]++;
            int x = i % cols;
            int y = i / cols;
            if (x < minX[label]) minX[label] = x;
            if (x > maxX[label]) maxX[label] = x;
            if (y < minY[label]) minY[label] = y;
            if (y > maxY[label]) maxY[label] = y;
        }

        long minArea = Math.Max(6, (long)(0.35 * strokeWidth * strokeWidth));
        long largest = 0;
        for (int i = 1; i < count; i++)
        {
            if (areas[i] >= minArea && areas[i] > largest)
            {
                largest = areas[i];
            }
        }

        // The crop box ignores components that are tiny next to the main
        // stroke mass (scanner specks), while the mask itself only drops
        // sub-stroke noise so dots and short marks survive.
        long boxThreshold = Math.Max(minArea, (long)(0.02 * largest));

        var keep = new bool[count];
        kept = 0;
        int boxLeft = int.MaxValue;
        int boxTop = int.MaxValue;
        int boxRight = -1;
        int boxBottom = -1;
        for (int i = 1; i < count; i++)
        {
            if (areas[i] < minArea)
            {
                continue;
            }

            keep[i] = true;
            kept++;
            if (areas[i] >= boxThreshold)
            {
                if (minX[i] < boxLeft) boxLeft = minX[i];
                if (minY[i] < boxTop) boxTop = minY[i];
                if (maxX[i] > boxRight) boxRight = maxX[i];
                if (maxY[i] > boxBottom) boxBottom = maxY[i];
            }
        }

        if (boxRight < 0)
        {
            // Nothing significant: fall back to the full ink extent.
            boxLeft = 0;
            boxTop = 0;
            boxRight = cols - 1;
            boxBottom = binary.Rows - 1;
        }

        significantBox = Rect.FromLTRB(boxLeft, boxTop, boxRight, boxBottom);

        var output = new byte[source.Length];
        for (int i = 0; i < source.Length; i++)
        {
            if (source[i] == 0)
            {
                continue;
            }

            int label = labelData[i];
            if (label > 0 && keep[label])
            {
                output[i] = 255;
            }
        }

        var result = new Mat(binary.Rows, binary.Cols, MatType.CV_8UC1);
        result.SetArray(output);
        return result;
    }

    /// PCA of the ink pixels: the dominant direction of the strokes,
    /// wrapped to [-45°, 45°] so the axis closest to horizontal wins
    /// (a portrait-shaped signature must not be read as a vertical axis).
    private static double DominantAngle(Mat mask)
    {
        using var points = new Mat();
        Cv2.FindNonZero(mask, points);
        if (points.Empty())
        {
            return 0;
        }

        points.GetArray(out Point[] pixels);
        if (pixels.Length < 8)
        {
            return 0;
        }

        double sumX = 0;
        double sumY = 0;
        foreach (Point p in pixels)
        {
            sumX += p.X;
            sumY += p.Y;
        }

        double cx = sumX / pixels.Length;
        double cy = sumY / pixels.Length;

        double mu20 = 0;
        double mu02 = 0;
        double mu11 = 0;
        foreach (Point p in pixels)
        {
            double dx = p.X - cx;
            double dy = p.Y - cy;
            mu20 += dx * dx;
            mu02 += dy * dy;
            mu11 += dx * dy;
        }

        mu20 /= pixels.Length;
        mu02 /= pixels.Length;
        mu11 /= pixels.Length;

        double angle = 0.5 * Math.Atan2(2 * mu11, mu20 - mu02) * 180.0 / Math.PI;
        while (angle > 45)
        {
            angle -= 90;
        }

        while (angle < -45)
        {
            angle += 90;
        }

        return angle;
    }

    /// Rotates a mask by [degrees] (positive = counter-clockwise, the
    /// OpenCV convention), expanding the frame so nothing is clipped.
    private static Mat RotateMask(Mat mask, double degrees)
    {
        double radians = degrees * Math.PI / 180.0;
        double alpha = Math.Cos(radians);
        double beta = Math.Sin(radians);
        double cx = mask.Width / 2.0;
        double cy = mask.Height / 2.0;

        double cos = Math.Abs(alpha);
        double sin = Math.Abs(beta);
        int newW = (int)Math.Ceiling(mask.Width * cos + mask.Height * sin);
        int newH = (int)Math.Ceiling(mask.Width * sin + mask.Height * cos);

        var matrix = new Mat(2, 3, MatType.CV_64FC1);
        matrix.SetArray(new[]
        {
            alpha, beta, (1 - alpha) * cx - beta * cy + (newW / 2.0 - cx),
            -beta, alpha, beta * cx + (1 - alpha) * cy + (newH / 2.0 - cy),
        });

        var output = new Mat();
        Cv2.WarpAffine(
            mask, output, matrix, new Size(newW, newH),
            InterpolationFlags.Nearest, BorderTypes.Constant, Scalar.All(0));
        matrix.Dispose();
        return output;
    }

    private static Rect Pad(Rect box, int width, int height, double ratio)
    {
        int pad = (int)Math.Round(Math.Max(box.Width, box.Height) * ratio);
        pad = Math.Clamp(pad, 1, 24);
        int left = Math.Max(0, box.X - pad);
        int top = Math.Max(0, box.Y - pad);
        int right = Math.Min(width - 1, box.Right + pad);
        int bottom = Math.Min(height - 1, box.Bottom + pad);
        return new Rect(left, top, right - left + 1, bottom - top + 1);
    }

    private static Mat SubMask(Mat binary, Rect region)
    {
        var output = new Mat();
        using Mat roi = new Mat(binary, region);
        roi.CopyTo(output);
        return output;
    }

    /// Scales the crop so its ink spans [CanvasInkRadius] — the same
    /// rotation-invariant measure the resample keys off, so a rotated
    /// copy (whose bounding box grows) renders at the same scale as the
    /// original instead of shrinking next to it — then clamps that scale
    /// so the box still fits the canvas once the alignment search has
    /// rotated it by up to ±[AlignmentRotationDegrees] and shifted it by
    /// a few pixels. Aspect is preserved, never stretched.
    private static Mat FitToCanvas(Mat deskewed, Rect inkBox)
    {
        using Mat ink = new Mat(deskewed, inkBox);
        double radius = RmsRadius(ink);
        double scale = radius > 0 ? CanvasInkRadius / radius : 0;

        double w = Math.Max(1, inkBox.Width);
        double h = Math.Max(1, inkBox.Height);
        double radians = AlignmentRotationDegrees * Math.PI / 180.0;
        double cos = Math.Cos(radians);
        double sin = Math.Sin(radians);

        // Rotating the fitted box by ±12° grows it to
        // (w·cos + h·sin) x (w·sin + h·cos); the margin absorbs the
        // alignment translation (±5 px) and rounding.
        const double margin = 8;
        double fitW = (NormalizedSignature.CanvasWidth - 2 * margin) / (w * cos + h * sin);
        double fitH = (NormalizedSignature.CanvasHeight - 2 * margin) / (w * sin + h * cos);
        scale = Math.Min(scale, Math.Min(fitW, fitH));
        scale = Math.Max(scale, 1.0 / 4096);

        int outW = Math.Max(1, (int)Math.Round(inkBox.Width * scale));
        int outH = Math.Max(1, (int)Math.Round(inkBox.Height * scale));

        using var resized = new Mat();
        Cv2.Resize(ink, resized, new Size(outW, outH), 0, 0, InterpolationFlags.Linear);
        using var binaryResized = new Mat();
        Cv2.Threshold(resized, binaryResized, 127, 255, ThresholdTypes.Binary);

        // Mat(rows, cols) — rows is the height.
        var canvas = new Mat(
            NormalizedSignature.CanvasHeight,
            NormalizedSignature.CanvasWidth,
            MatType.CV_8UC1,
            Scalar.All(0));
        int offX = (NormalizedSignature.CanvasWidth - outW) / 2;
        int offY = (NormalizedSignature.CanvasHeight - outH) / 2;
        using Mat target = new Mat(canvas, new Rect(offX, offY, outW, outH));
        binaryResized.CopyTo(target);
        return canvas;
    }

    /// Root-mean-square distance of the ink pixels from their centroid:
    /// a LENGTH, so it scales linearly with capture resolution and does
    /// not move when a capture is rotated. Unlike the ink AREA it also
    /// barely moves when a threshold draws the strokes thicker or
    /// thinner — the stroke width cancels between the second moment and
    /// the ink count, which is what makes it usable as the canonical
    /// size measure.
    private static double RmsRadius(Mat mask)
    {
        mask.GetArray(out byte[] pixels);
        int cols = mask.Cols;

        double sumX = 0;
        double sumY = 0;
        int count = 0;
        for (int i = 0; i < pixels.Length; i++)
        {
            if (pixels[i] == 0)
            {
                continue;
            }

            sumX += i % cols;
            sumY += i / cols;
            count++;
        }

        if (count == 0)
        {
            return 0;
        }

        double cx = sumX / count;
        double cy = sumY / count;

        double sum = 0;
        for (int i = 0; i < pixels.Length; i++)
        {
            if (pixels[i] == 0)
            {
                continue;
            }

            double dx = (i % cols) - cx;
            double dy = (i / cols) - cy;
            sum += dx * dx + dy * dy;
        }

        return Math.Sqrt(sum / count);
    }

    private QualityMetrics Measure(
        DecodedImage image,
        Mat flat,
        Mat cropMask,
        Mat fullMask,
        Rect paddedBox,
        Rect frameBox,
        double strokeWidth,
        bool flipped,
        double deskew,
        double slant,
        double toSource)
    {
        int width = image.Width;
        int height = image.Height;

        // Masks and boxes live at the canonical measurement resolution;
        // everything that reads the source frame (gate numbers, blur and
        // contrast windows, border check) is mapped back so the reported
        // metrics stay in source pixels, exactly as the gate was
        // calibrated.
        Rect tight = Cv2.BoundingRect(cropMask);
        Rect tightSrc = MapToSource(tight, toSource, width, height);
        Rect paddedSrc = MapToSource(paddedBox, toSource, width, height);
        Rect frameSrc = MapToSource(frameBox, toSource, width, height);
        double strokeSource = strokeWidth * toSource;

        long inkPixels = Cv2.CountNonZero(cropMask);
        long total = (long)width * height;
        double inkRatio = inkPixels * toSource * toSource / (double)total;
        double coverage = inkPixels / (double)Math.Max(1, (long)tight.Width * tight.Height);

        using var mean = new Mat();
        using var stddev = new Mat();

        // Blur: variance of the Laplacian over the flattened ink region
        // (generous margins, so blank paper does not dilute the number the
        // way a whole-frame measurement would).
        Rect blurWindow = Pad(tightSrc, width, height, 0.10);
        using var flatRegion = new Mat(flat, blurWindow);
        using var regionMask = new Mat(
            flatRegion.Rows, flatRegion.Cols, MatType.CV_8UC1, Scalar.All(255));
        using var lap = new Mat();
        Cv2.Laplacian(flatRegion, lap, MatType.CV_64F);
        Cv2.MeanStdDev(lap, mean, stddev, regionMask);
        double blurVariance = stddev.At<double>(0) * stddev.At<double>(0);

        // Contrast: background vs ink luminance on the flattened image.
        // A band around every stroke (2x stroke width) is anti-aliasing and
        // resampling ringing, not paper: exclude it from all background
        // stats so soft edges cannot masquerade as a mottled background.
        // The band is in canonical pixels; the cap only guards against
        // absurd kernels (an upscaled tiny scan legitimately measures a
        // much thicker stroke than the old source-resolution cap assumed).
        int band = (int)Math.Clamp(4 * strokeWidth + 3, 7, 401);
        using var bandKernel = Cv2.GetStructuringElement(
            MorphShapes.Rect, new Size(band, band));
        using var nearInk = new Mat();
        using var bgOnly = new Mat();
        Cv2.Dilate(fullMask, nearInk, bandKernel);
        Cv2.BitwiseNot(nearInk, bgOnly);
        if (Cv2.CountNonZero(bgOnly) < 100)
        {
            // Ink covers the frame: fall back to everything that is not ink.
            Cv2.BitwiseNot(fullMask, bgOnly);
        }

        // The statistics below run over the source frame, so the canonical
        // masks are nearest-neighbour resampled back (binary masks: block
        // replication preserves the classification exactly).
        Mat bgStats = bgOnly;
        bool ownBgStats = false;
        Mat inkStats = cropMask; // cropMask itself stays owned by the caller
        bool ownInkStats = false;
        if (toSource != 1.0)
        {
            bgStats = ResizeNearest(bgOnly, width, height);
            ownBgStats = true;
            inkStats = ResizeNearest(cropMask, paddedSrc.Width, paddedSrc.Height);
            ownInkStats = true;
        }

        using var flatRegionInk = new Mat(flat, paddedSrc);
        Cv2.MeanStdDev(flat, mean, stddev, bgStats);
        double bgMean = mean.At<double>(0);
        Cv2.MeanStdDev(flatRegionInk, mean, stddev, inkStats);
        double inkMean = mean.At<double>(0);
        double contrast = Math.Max(0, bgMean - inkMean);

        // Background stability on the *original* luminance (before
        // flattening) — this is where shadows and paper texture show up.
        Mat source = image.Gray;
        Cv2.MeanStdDev(source, mean, stddev, bgStats);
        double backgroundStdDev = stddev.At<double>(0);
        double borderStdDev = BorderStdDev(source, bgStats);

        if (ownBgStats)
        {
            bgStats.Dispose();
        }

        if (ownInkStats)
        {
            inkStats.Dispose();
        }

        bool touches =
            frameSrc.X <= 1 ||
            frameSrc.Y <= 1 ||
            frameSrc.Right >= width - 2 ||
            frameSrc.Bottom >= height - 2;

        return new QualityMetrics
        {
            ImageWidth = width,
            ImageHeight = height,
            InkWidth = tightSrc.Width,
            InkHeight = tightSrc.Height,
            InkRatio = inkRatio,
            Coverage = coverage,
            BlurVariance = blurVariance,
            Contrast = contrast,
            BackgroundStdDev = backgroundStdDev,
            BorderStdDev = borderStdDev,
            StrokeWidth = strokeSource,
            TouchesBorder = touches,
            PolarityFlipped = flipped,
            DeskewDegrees = Math.Abs(deskew),
            SlantDegrees = slant,
        };
    }

    /// Maps a canonical-resolution box back onto the source frame,
    /// clipped so that rounding can never leave the image.
    private static Rect MapToSource(Rect box, double toSource, int width, int height)
    {
        if (toSource == 1.0)
        {
            return box;
        }

        int x0 = Math.Clamp((int)Math.Round(box.X * toSource), 0, width - 1);
        int y0 = Math.Clamp((int)Math.Round(box.Y * toSource), 0, height - 1);
        int x1 = Math.Clamp((int)Math.Round(box.Right * toSource), x0 + 1, width);
        int y1 = Math.Clamp((int)Math.Round(box.Bottom * toSource), y0 + 1, height);
        return new Rect(x0, y0, x1 - x0, y1 - y0);
    }

    private static Mat ResizeNearest(Mat mask, int width, int height)
    {
        var resampled = new Mat();
        Cv2.Resize(
            mask, resampled, new Size(width, height), 0, 0,
            InterpolationFlags.Nearest);
        return resampled;
    }

    /// Std-dev of the outer 4% frame ring, background pixels only: uneven
    /// lighting shows here even when the ink itself looks fine.
    private static double BorderStdDev(Mat source, Mat backgroundMask)
    {
        int marginX = Math.Max(1, (int)(source.Width * 0.04));
        int marginY = Math.Max(1, (int)(source.Height * 0.04));

        using var ring = new Mat(source.Rows, source.Cols, MatType.CV_8UC1, Scalar.All(255));
        Cv2.Rectangle(
            ring,
            new Rect(marginX, marginY,
                Math.Max(1, source.Width - 2 * marginX), Math.Max(1, source.Height - 2 * marginY)),
            Scalar.All(0),
            -1);

        // ring = border AND background (ink crossing the edge is not texture)
        using var mask = new Mat();
        Cv2.BitwiseAnd(ring, backgroundMask, mask);

        using var mean = new Mat();
        using var stddev = new Mat();
        Cv2.MeanStdDev(source, mean, stddev, mask);
        return stddev.At<double>(0);
    }
}
