using OpenCvSharp;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// SCRATCH (Phase 6D Step 4): find WHERE the G03 stroke-width and
/// component measurements diverge between the original and its 2x
/// upscale. Replicates the normalizer's threshold passes with logging,
/// plus independent stroke estimators on the final masks.
public class Step4StrokeProbeTests
{
    [Fact]
    public void Probe_threshold_passes_and_estimators()
    {
        FixturePair g03 = Fixtures.Single("G03");
        var sb = new System.Text.StringBuilder();

        foreach ((string label, byte[] bytes) in new[]
                 {
                     ("A orig ", g03.A),
                     ("B 2x   ", g03.B),
                     ("A 0.5x ", Fixtures.Single("G02").B),
                 })
        {
            using DecodedImage decoded = ImageLoader.Load(bytes);
            using NormalizedSignature n = new SignatureNormalizer().Normalize(decoded);

            // Independent estimators on the FINAL mask.
            (double areaPerim, double perimeter, long area) = AreaPerimeter(n.Binary);

            sb.AppendLine(
                $"{label}: p99={n.Quality.StrokeWidth:F1} " +
                $"2A/P={areaPerim:F1} (area={area} peri={perimeter:F0}) " +
                $"inkH={n.Quality.InkHeight} comp_src={n.ComponentCount} " +
                $"comp_canvas={Components(n.Canvas)} " +
                $"canvasBox={BBox(n.Canvas)} inkBox={n.InkBox.Width}x{n.InkBox.Height}");
        }

        // Pass-by-pass stroke measurement (replicates Normalize's loop).
        sb.AppendLine("--- threshold passes ---");
        foreach ((string label, byte[] bytes) in new[]
                 {
                     ("A orig ", g03.A),
                     ("B 2x   ", g03.B),
                 })
        {
            using DecodedImage decoded = ImageLoader.Load(bytes);
            using Mat gray = decoded.Gray;
            Mat background = EstimateBackground(gray);
            Mat flat = Flatten(gray, background);
            background.Dispose();
            var smooth = new Mat();
            Cv2.GaussianBlur(flat, smooth, new Size(3, 3), 0);
            flat.Dispose();

            int block = StrokeAwareBlock(smooth, 0);
            Mat binary = Adaptive(smooth, block);
            double stroke = StrokeP99(binary);
            sb.AppendLine($"{label}: pass0 block={block} stroke={stroke:F1}");

            for (int pass = 1; pass < 3; pass++)
            {
                int wanted = StrokeAwareBlock(smooth, stroke);
                if (wanted <= block)
                {
                    sb.AppendLine($"{label}: pass{pass} wanted={wanted} <= block={block} -> stop");
                    break;
                }

                binary.Dispose();
                block = wanted;
                binary = Adaptive(smooth, block);
                stroke = StrokeP99(binary);
                sb.AppendLine($"{label}: pass{pass} block={block} stroke={stroke:F1}");
            }

            binary.Dispose();
            smooth.Dispose();
        }

        // Blur-equivariance test: does a pre-blur kernel scaled with the
        // resolution make the 2x mask match the original's topology?
        sb.AppendLine("--- pre-blur kernels (comp | p99 | 2A/P) ---");
        foreach ((string label, byte[] bytes) in new[]
                 {
                     ("A orig ", g03.A),
                     ("B 2x   ", g03.B),
                 })
        {
            using DecodedImage decoded = ImageLoader.Load(bytes);
            using Mat gray = decoded.Gray;
            Mat background = EstimateBackground(gray);
            Mat flat = Flatten(gray, background);
            background.Dispose();

            foreach (int kernel in new[] { 3, 5, 7, 9, 11, 13, 15 })
            {
                var smooth = new Mat();
                Cv2.GaussianBlur(flat, smooth, new Size(kernel, kernel), 0);
                int block = StrokeAwareBlock(smooth, 0);
                Mat binary = Adaptive(smooth, block);
                double stroke = StrokeP99(binary);
                for (int pass = 1; pass < 3; pass++)
                {
                    int wanted = StrokeAwareBlock(smooth, stroke);
                    if (wanted <= block)
                    {
                        break;
                    }

                    binary.Dispose();
                    block = wanted;
                    binary = Adaptive(smooth, block);
                    stroke = StrokeP99(binary);
                }

                (double ap, _, _) = AreaPerimeter(binary);
                sb.Append($"{label} k={kernel,2}: comp={Components(binary),2} p99={stroke,4:F1} 2A/P={ap,5:F1} | ");
                binary.Dispose();
                smooth.Dispose();
            }

            sb.AppendLine();
            flat.Dispose();
        }

        throw new Xunit.Sdk.XunitException(sb.ToString());
    }

    private static (double, double, long) AreaPerimeter(Mat mask)
    {
        Cv2.FindContours(mask, out Point[][] contours, out _, RetrievalModes.External,
            ContourApproximationModes.ApproxSimple);
        double peri = 0;
        foreach (Point[] c in contours)
        {
            peri += Cv2.ArcLength(c, true);
        }

        long area = Cv2.CountNonZero(mask);
        return (peri > 0 ? 2.0 * area / peri : 0, peri, area);
    }

    private static int Components(Mat mask) =>
        Cv2.ConnectedComponents(mask, new Mat(), PixelConnectivity.Connectivity8) - 1;

    private static string BBox(Mat mask)
    {
        Rect r = Cv2.BoundingRect(mask);
        return $"{r.Width}x{r.Height}";
    }

    // --- replicated normalizer helpers (private there) ---------------------

    private static Mat EstimateBackground(Mat gray)
    {
        int w = Math.Max(8, gray.Width / 8);
        int h = Math.Max(8, gray.Height / 8);
        using var small = new Mat();
        Cv2.Resize(gray, small, new Size(w, h), 0, 0, InterpolationFlags.Linear);
        using var filtered = new Mat();
        Cv2.MedianBlur(small, filtered, 9);
        var background = new Mat();
        Cv2.GaussianBlur(filtered, background, new Size(5, 5), 0);
        Cv2.Resize(background, background, gray.Size(), 0, 0, InterpolationFlags.Linear);
        return background;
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

    private static Mat Adaptive(Mat smooth, int block)
    {
        var binary = new Mat();
        Cv2.AdaptiveThreshold(smooth, binary, 255, AdaptiveThresholdTypes.GaussianC,
            ThresholdTypes.BinaryInv, block, 8);
        double ratio = Cv2.CountNonZero(binary) / (double)((long)smooth.Width * smooth.Height);
        if (ratio > 0.45 || ratio < 0.0004)
        {
            using var otsu = new Mat();
            double threshold = Cv2.Threshold(smooth, otsu, 0, 255,
                ThresholdTypes.Binary | ThresholdTypes.Otsu);
            Cv2.Threshold(smooth, binary, threshold, 255, ThresholdTypes.BinaryInv);
            ratio = Cv2.CountNonZero(binary) / (double)((long)smooth.Width * smooth.Height);
            if (ratio > 0.45)
            {
                Cv2.BitwiseNot(binary, binary);
            }
        }

        return binary;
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
}
