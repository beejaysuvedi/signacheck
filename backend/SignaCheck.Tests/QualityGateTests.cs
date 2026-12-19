using OpenCvSharp;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// Step 4 — the quality gate must reject measurably unusable captures
/// while every genuine fixture (including the r=2 blur, the tiny scan,
/// the washed-out dark capture and the unevenly-lit capture) passes.
/// </summary>
public class QualityGateTests
{
    /// Signature-like stroke: a sine wave plus a cross, drawn dark on
    /// white — close enough in structure to a real signature for the
    /// gate (it has real ink, real background, real stroke width).
    private static Mat DrawSignature(int width = 900, int height = 600, int thickness = 4)
    {
        var mat = new Mat(height, width, MatType.CV_8UC1, Scalar.White);
        var points = new List<Point>();
        for (int x = 60; x < width - 60; x++)
        {
            double y = height / 2 + Math.Sin(x / 40.0) * height * 0.22;
            points.Add(new Point(x, y));
        }

        for (int i = 1; i < points.Count; i++)
        {
            Cv2.Line(mat, points[i - 1], points[i], Scalar.Black, thickness, LineTypes.AntiAlias);
        }

        Cv2.Line(
            mat,
            new Point(width / 2 - 30, height / 2 - 40),
            new Point(width / 2 + 30, height / 2 + 40),
            Scalar.Black, thickness, LineTypes.AntiAlias);
        return mat;
    }

    private static byte[] Png(Mat mat)
    {
        Cv2.ImEncode(".png", mat, out byte[] bytes);
        return bytes;
    }

    private static NormalizedSignature Normalize(Mat mat)
    {
        using DecodedImage decoded = ImageLoader.Load(Png(mat));
        var normalizer = new SignatureNormalizer();
        return normalizer.Normalize(decoded);
    }

    private static (NormalizedSignature Signature, List<QualityIssue> Issues) Gate(Mat mat)
    {
        NormalizedSignature signature = Normalize(mat);
        List<QualityIssue> issues = ImageQualityGate.Check(signature, "test");
        return (signature, issues);
    }

    // -------------------------------------------------------------------------
    // Healthy captures pass (the constructed stroke is the control)
    // -------------------------------------------------------------------------

    [Fact]
    public void Clear_signature_passes_the_gate()
    {
        using Mat mat = DrawSignature();
        (_, List<QualityIssue> issues) = Gate(mat);
        Assert.Empty(issues);
    }

    // -------------------------------------------------------------------------
    // Constructed severe degradations are rejected with a reason
    // -------------------------------------------------------------------------

    [Fact]
    public void Tiny_capture_is_rejected()
    {
        using Mat mat = DrawSignature(width: 80, height: 60, thickness: 1);
        (_, List<QualityIssue> issues) = Gate(mat);
        Assert.Contains(issues, i => i.Code == "resolution");
    }

    [Fact]
    public void Heavy_blur_is_rejected()
    {
        using Mat clear = DrawSignature();
        using Mat blurred = new();
        // Severe defocus: sigma is larger than a whole stroke width.
        Cv2.GaussianBlur(clear, blurred, new Size(31, 31), 9);
        (_, List<QualityIssue> issues) = Gate(blurred);
        Assert.Contains(issues, i => i.Code == "blur");
    }

    [Fact]
    public void Washed_out_capture_is_rejected()
    {
        using Mat clear = DrawSignature();
        using Mat washed = new();
        // Near-white ink on white paper: contrast collapses.
        Cv2.AddWeighted(clear, 0.06, new Mat(clear.Size(), clear.Type(), Scalar.White), 0.94, 0, washed);
        (_, List<QualityIssue> issues) = Gate(washed);
        Assert.NotEmpty(issues);
    }

    [Fact]
    public void Heavy_shadow_is_rejected()
    {
        using Mat clear = DrawSignature();
        using Mat shadow = clear.Clone();
        // A hard shadow across the left half of the page: the paper
        // luminance varies far more than the gate tolerates.
        using Mat mask = new(shadow.Size(), MatType.CV_8UC1, Scalar.Black);
        Cv2.Rectangle(
            mask, new Rect(0, 0, shadow.Cols / 2, shadow.Rows), Scalar.White, -1);
        shadow.SetTo(new Scalar(90), mask);
        (_, List<QualityIssue> issues) = Gate(shadow);
        Assert.Contains(issues, i => i.Code == "background");
    }

    [Fact]
    public void Ink_starved_capture_is_rejected()
    {
        using Mat mat = DrawSignature(thickness: 1);
        using Mat faded = new();
        // Almost no ink left after thresholding.
        mat.ConvertTo(faded, MatType.CV_8UC1, 0.10, 235);
        (_, List<QualityIssue> issues) = Gate(faded);
        Assert.NotEmpty(issues);
    }

    [Fact]
    public void Signature_cropped_at_the_frame_edge_is_rejected()
    {
        using Mat mat = DrawSignature();
        // Overwrite the border rows/cols so the ink runs off the frame.
        Cv2.Rectangle(mat, new Rect(0, 0, mat.Cols, 1), Scalar.Black, -1);
        (_, List<QualityIssue> issues) = Gate(mat);
        Assert.Contains(issues, i => i.Code == "edge");
    }

    // -------------------------------------------------------------------------
    // Every genuine fixture passes (no false rescans)
    // -------------------------------------------------------------------------

    [Fact]
    public void Every_genuine_fixture_passes_the_gate()
    {
        var failures = new List<string>();
        foreach (FixturePair pair in Fixtures.All.Where(p => p.Genuine))
        {
            foreach ((string label, byte[] bytes) in new[]
                     {
                         ($"{pair.Id}a", pair.A),
                         ($"{pair.Id}b", pair.B),
                     })
            {
                using DecodedImage decoded = ImageLoader.Load(bytes);
                var normalizer = new SignatureNormalizer();
                using NormalizedSignature signature = normalizer.Normalize(decoded);
                List<QualityIssue> issues = ImageQualityGate.Check(signature, label);
                if (issues.Count > 0)
                {
                    failures.Add(
                        $"{label}: {string.Join("; ", issues.Select(i => i.Code))}");
                }
            }
        }

        Assert.True(
            failures.Count == 0,
            "Genuine fixtures must pass the gate:\n" + string.Join("\n", failures));
    }

    [Fact]
    public void Degraded_genuine_variants_still_pass()
    {
        // Fixtures that carry real degradation: r=2 blur (G06), the 140 px
        // scan (G09), the transparent PNG (G10), the dark low-light capture
        // (G11) and the unevenly lit capture (G13) — none may trigger a
        // rescan.
        string[] degraded = ["G06", "G09", "G10", "G11", "G13"];

        var failures = new List<string>();
        foreach (FixturePair pair in Fixtures.All
                     .Where(p => p.Genuine && degraded.Contains(p.Id)))
        {
            foreach ((string label, byte[] bytes) in new[]
                     {
                         ($"{pair.Id}a", pair.A),
                         ($"{pair.Id}b", pair.B),
                     })
            {
                using DecodedImage decoded = ImageLoader.Load(bytes);
                var normalizer = new SignatureNormalizer();
                using NormalizedSignature signature = normalizer.Normalize(decoded);
                List<QualityIssue> issues = ImageQualityGate.Check(signature, label);
                if (issues.Count > 0)
                {
                    failures.Add(
                        $"{label}: {string.Join("; ", issues.Select(i => i.Code))}");
                }
            }
        }

        Assert.True(
            failures.Count == 0,
            "Degraded genuine fixtures must still pass:\n" + string.Join("\n", failures));
    }
}
