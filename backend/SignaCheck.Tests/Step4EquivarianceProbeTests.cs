using System.Text;
using OpenCvSharp;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// SCRATCH (Phase 6D Step 4): WHY does the 2x capture's canonical mask
/// read ~20% thinner strokes (and fragment into 6 components) than the
/// original at the same window? Matrix probe over the plausible causes —
/// where the pre-blur runs, the local-window size, the threshold
/// constant, the resample interpolation and the background flatten —
/// reporting stroke width in source pixels normalised by the signature's
/// own RMS radius, which is the number that has to match across sides
/// for the pipeline to be scale-equivariant.
public class Step4EquivarianceProbeTests
{
    private sealed record Variant(
        string Name,
        bool BlurAfterResample = false,
        int Kernel = 3,
        int ForcedWindow = 0,   // 0 = the normalizer's stroke-aware loop
        int C = 8,
        bool FlattenImage = true,
        InterpolationFlags Interp = InterpolationFlags.Area);

    private static readonly Variant[] Variants =
    {
        new("current   "),
        new("post k3   ", BlurAfterResample: true, Kernel: 3),
        new("post k5   ", BlurAfterResample: true, Kernel: 5),
        new("post k7   ", BlurAfterResample: true, Kernel: 7),
        new("win 51    ", ForcedWindow: 51),
        new("win 59    ", ForcedWindow: 59),
        new("win 75    ", ForcedWindow: 75),
        new("C 4       ", C: 4),
        new("C 16      ", C: 16),
        new("linear    ", Interp: InterpolationFlags.Linear),
        new("noflat    ", FlattenImage: false),
    };

    [Fact]
    public void Probe_scale_equivariance_matrix()
    {
        var sides = new (string Label, byte[] Bytes)[]
        {
            ("A    ", Fixtures.Single("G01").A),
            ("B 2x ", Fixtures.Single("G03").B),
            ("B 0.5", Fixtures.Single("G02").B),
        };

        var sb = new StringBuilder();
        sb.AppendLine("variant     | side | toSrc | p99src | p99/rms | comp | 2A/P | rmsSrc");
        foreach (Variant v in Variants)
        {
            foreach ((string label, byte[] bytes) in sides)
            {
                using DecodedImage decoded = ImageLoader.Load(bytes);
                using Mat gray = decoded.Gray;

                Mat baseImage = v.FlattenImage
                    ? Flatten(gray, EstimateBackground(gray))
                    : gray.Clone();

                // Same probe the normalizer runs: the canonical factor
                // (and therefore the reference RMS radius) is fixed per
                // side for every variant, so only the mask build varies.
                (double factor, double rmsSource) = RadiusFactor(baseImage);
                double toSource = 1.0 / factor;

                using Mat resampled = Resample(baseImage, factor, v.Interp);
                using Mat smooth = v.BlurAfterResample
                    ? Blur(resampled, v.Kernel)
                    : resampled.Clone();

                using Mat mask = Threshold(smooth, v.ForcedWindow, v.C, out _);

                double p99 = StrokeP99(mask);
                int comp = Components(mask);
                double twoAP = AreaPerimeter(mask);
                double p99Source = p99 * toSource;

                sb.AppendLine(
                    $"{v.Name} | {label} | {factor,5:F3} | {p99Source,6:F1} | " +
                    $"{p99Source / rmsSource,7:F4} | {comp,4} | {twoAP,5:F1} | {rmsSource,6:F1}");

                baseImage.Dispose();
            }
        }

        throw new Xunit.Sdk.XunitException(sb.ToString());
    }

    // --- pipeline pieces under test -------------------------------------

    private static (double Factor, double RmsSource) RadiusFactor(Mat baseImage)
    {
        using Mat probeSmooth = Blur(baseImage, 3);
        using Mat probe = Threshold(probeSmooth, 0, 8, out _);
        double stroke = StrokeP99(probe);
        using Mat cleaned = Clean(probe, stroke);
        double rms = RmsRadius(cleaned);

        // Spelled out (rather than read from SignatureNormalizer) so the
        // probe also runs against a stashed baseline for comparison.
        const double canonicalRadius = 224;
        double factor = rms > 0 ? canonicalRadius / rms : 1.0;
        factor = Math.Clamp(factor, 1.0 / 32.0, 32.0);
        if (Math.Abs(factor - 1.0) <= 0.005)
        {
            factor = 1.0;
        }

        return (factor, rms);
    }

    private static Mat Resample(Mat image, double factor, InterpolationFlags interp)
    {
        var output = new Mat();
        if (Math.Abs(factor - 1.0) < 1e-9)
        {
            image.CopyTo(output);
            return output;
        }

        Cv2.Resize(
            image, output, new Size(0, 0), factor, factor,
            factor < 1 ? interp : InterpolationFlags.Linear);
        return output;
    }

    /// The normalizer's threshold pass: adaptive window (or the forced
    /// one), stroke-aware re-threshold loop, Otsu fallback.
    private static Mat Threshold(Mat smooth, int forcedWindow, int c, out int blockUsed)
    {
        int block = forcedWindow > 0 ? forcedWindow : StrokeAwareBlock(smooth, 0);
        Mat binary = Adaptive(smooth, block, c);

        double stroke = StrokeP99(binary);
        for (int pass = 0; pass < 3 && forcedWindow == 0; pass++)
        {
            int wanted = StrokeAwareBlock(smooth, stroke);
            if (wanted <= block)
            {
                break;
            }

            block = wanted;
            binary.Dispose();
            binary = Adaptive(smooth, block, c);
            stroke = StrokeP99(binary);
        }

        blockUsed = block;
        return binary;
    }

    private static Mat Adaptive(Mat smooth, int block, int c)
    {
        var output = new Mat();
        Cv2.AdaptiveThreshold(
            smooth, output, 255, AdaptiveThresholdTypes.GaussianC,
            ThresholdTypes.BinaryInv, block, c);
        double ratio = Cv2.CountNonZero(output) / (double)((long)smooth.Width * smooth.Height);
        if (ratio > 0.45 || ratio < 0.0004)
        {
            using var otsu = new Mat();
            double threshold = Cv2.Threshold(
                smooth, otsu, 0, 255, ThresholdTypes.Binary | ThresholdTypes.Otsu);
            Cv2.Threshold(smooth, output, threshold, 255, ThresholdTypes.BinaryInv);
            ratio = Cv2.CountNonZero(output) / (double)((long)smooth.Width * smooth.Height);
            if (ratio > 0.45)
            {
                Cv2.BitwiseNot(output, output);
            }
        }

        return output;
    }

    private static Mat Blur(Mat image, int kernel)
    {
        var output = new Mat();
        Cv2.GaussianBlur(image, output, new Size(kernel, kernel), 0);
        return output;
    }

    // --- replicated normalizer helpers ----------------------------------

    /// Replica of the normalizer's background estimate, stroke-adaptive
    /// divisor included (see SignatureNormalizer.EstimateBackground).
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

    private static double EstimateInkStroke(Mat gray)
    {
        using var bright = new Mat();
        Cv2.Threshold(gray, bright, 0, 255, ThresholdTypes.Binary | ThresholdTypes.Otsu);
        using var dark = new Mat();
        Cv2.BitwiseNot(bright, dark);
        double stroke = Math.Min(StrokeP99(bright), StrokeP99(dark));
        return Math.Clamp(stroke, 1, 4096);
    }

    private static Mat Flatten(Mat gray, Mat background)
    {
        using var grayF = new Mat();
        using var bgF = new Mat();
        using var diff = new Mat();
        using var constant = new Mat(gray.Rows, gray.Cols, MatType.CV_32FC1, new Scalar(255.0));
        gray.ConvertTo(grayF, MatType.CV_32FC1);
        background.ConvertTo(bgF, MatType.CV_32FC1);
        Cv2.Subtract(grayF, bgF, diff);
        Cv2.Add(diff, constant, diff);
        var flat = new Mat();
        diff.ConvertTo(flat, MatType.CV_8UC1);
        background.Dispose();
        return flat;
    }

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

    private static double StrokeP99(Mat binary)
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

    private static int Components(Mat mask) =>
        Cv2.ConnectedComponents(mask, new Mat(), PixelConnectivity.Connectivity8) - 1;

    private static double AreaPerimeter(Mat mask)
    {
        Cv2.FindContours(mask, out Point[][] contours, out _, RetrievalModes.External,
            ContourApproximationModes.ApproxSimple);
        double perimeter = 0;
        foreach (Point[] c in contours)
        {
            perimeter += Cv2.ArcLength(c, true);
        }

        long area = Cv2.CountNonZero(mask);
        return perimeter > 0 ? 2.0 * area / perimeter : 0;
    }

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

    private static Mat Clean(Mat binary, double strokeWidth)
    {
        using var labels = new Mat();
        int count = Cv2.ConnectedComponents(
            binary, labels, PixelConnectivity.Connectivity8, MatType.CV_32SC1);
        labels.GetArray(out int[] labelData);
        binary.GetArray(out byte[] source);

        var areas = new long[count];
        for (int i = 0; i < count; i++)
        {
            areas[i] = 0;
        }

        for (int i = 0; i < source.Length; i++)
        {
            if (source[i] == 0)
            {
                continue;
            }

            int label = labelData[i];
            if (label > 0)
            {
                areas[label]++;
            }
        }

        long minArea = Math.Max(6, (long)(0.35 * strokeWidth * strokeWidth));
        var keep = new bool[count];
        for (int i = 1; i < count; i++)
        {
            keep[i] = areas[i] >= minArea;
        }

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
}
