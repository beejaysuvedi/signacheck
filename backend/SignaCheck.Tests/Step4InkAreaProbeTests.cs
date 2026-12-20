using OpenCvSharp;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// SCRATCH (Phase 6D Step 4): the probe numbers the canonical resample
/// keys off — ink-pixel count, ink box and RMS ink radius of every
/// fixture side at source resolution, plus the factor each would get
/// from the height rule, the area rule (CanonicalInkPixels) and the
/// radius rule.
public class Step4InkAreaProbeTests
{
    [Fact]
    public void Probe_ink_area_per_fixture_side()
    {
        var sb = new System.Text.StringBuilder();
        sb.AppendLine("id    side | frame      | box WxH  | inkPx  | rmsR  | factorH | factorA | factorR");
        foreach (string id in new[] { "G01", "G02", "G03", "G04", "G05" })
        {
            FixturePair p = Fixtures.Single(id);
            foreach ((string side, byte[] bytes) in new[] { ("A", p.A), ("B", p.B) })
            {
                using DecodedImage decoded = ImageLoader.Load(bytes);
                (long inkPx, Rect box, double rms) = Probe(decoded.Gray);
                // factorH / factorA = the rules the radius rule replaced
                // (reference ink-box height 456, reference ink area
                // 36000), kept here to show what each would have done.
                const int oldCanonicalHeight = 456;
                const long oldCanonicalArea = 36000;
                double factorH = box.Height > 0
                    ? oldCanonicalHeight / (double)box.Height
                    : 0;
                double factorA = inkPx > 0
                    ? Math.Sqrt(oldCanonicalArea / (double)inkPx)
                    : 0;
                double factorR = rms > 0
                    ? SignatureNormalizer.CanonicalInkRadius / rms
                    : 0;
                sb.AppendLine(
                    $"{id,-5} {side}    | {decoded.Gray.Width,4}x{decoded.Gray.Height,-4} | " +
                    $"{box.Width,4}x{box.Height,-4} | {inkPx,6} | {rms,5:F1} | {factorH,7:F3} | " +
                    $"{factorA,7:F3} | {factorR,7:F3}");
            }
        }

        throw new Xunit.Sdk.XunitException(sb.ToString());
    }

    /// Replicates SignatureNormalizer.ResampleToCanonical's probe pass.
    private static (long, Rect, double) Probe(Mat gray)
    {
        using var background = EstimateBackground(gray);
        using Mat flat = Flatten(gray, background);
        using var smooth = new Mat();
        Cv2.GaussianBlur(flat, smooth, new Size(3, 3), 0);

        using Mat binary = Adaptive(smooth);
        double stroke = StrokeP99(binary);
        using Mat cleaned = Clean(binary, stroke, out Rect box);
        return (Cv2.CountNonZero(cleaned), box, RmsRadius(cleaned));
    }

    /// Root-mean-square distance of the ink pixels from their centroid:
    /// a length that scales linearly with resolution and does not change
    /// under rotation — and, unlike the ink AREA, it barely moves when a
    /// threshold makes the strokes a little thicker or thinner (the
    /// stroke width cancels between numerator and denominator).
    private static double RmsRadius(Mat mask)
    {
        mask.GetArray(out byte[] pixels);
        int cols = mask.Cols;
        double sumX = 0, sumY = 0;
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

    private static Mat Adaptive(Mat smooth)
    {
        int block = Math.Clamp(Math.Max(11, (int)(Math.Min(smooth.Width, smooth.Height) / 15.0) | 1), 11, 51);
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

    private static Mat Clean(Mat binary, double strokeWidth, out Rect significantBox)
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
                continue;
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

        long boxThreshold = Math.Max(minArea, (long)(0.02 * largest));
        var keep = new bool[count];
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
}
