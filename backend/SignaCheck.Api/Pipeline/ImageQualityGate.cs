using SignaCheck.Api.Pipeline;

namespace SignaCheck.Api.Pipeline;

/// One reason a capture cannot be compared reliably, with the measurement
/// that triggered it (so the message can quote a real number).
public sealed record QualityIssue(
    string Side,
    string Code,
    string Message,
    double Value,
    double Threshold);

/// Step 4 — per-image quality gate.
///
/// Thresholds are calibrated on the labelled fixture set exported from
/// Flutter (`backend/SignaCheck.Tests/Fixtures`): every genuine fixture
/// passes with margin, and the gate fires only for captures that are
/// measurably unusable (too small, too blurry, washed out, unevenly lit,
/// ink-starved, or cropped at the frame edge). Values below are the
/// measured worst case among genuine fixtures in brackets:
///
///  * resolution   — short side >= 100 px and ink height >= 20 px
///                   (genuine min: 140 px / 41 px)
///  * blur         — Laplacian variance of the flattened ink region >= 2
///                   (genuine min: 3.7 for the r=2 blurred fixture)
///  * contrast     — background minus ink luminance >= 40
///                   (genuine min: 82.7)
///  * background   — luminance std-dev of paper away from the strokes
///                   <= 25 (genuine max: 6.7 background / 7.8 border)
///  * ink amount   — ink share of the frame within [0.001, 0.30]
///                   (genuine range: 0.029 … 0.076)
///  * edge cropping — ink must not touch the frame edge
///                   (genuine: never)
///
/// A failing image yields "rescan needed" with the reason instead of a
/// confident score.
/// </summary>
public static class ImageQualityGate
{
    public const int MinImageSide = 100;
    public const int MinInkHeight = 20;
    public const double MinBlurVariance = 2.0;
    public const double MinContrast = 40.0;
    public const double MaxBackgroundStdDev = 25.0;
    public const double MaxBorderStdDev = 25.0;
    public const double MinInkRatio = 0.001;
    public const double MaxInkRatio = 0.30;

    public static List<QualityIssue> Check(NormalizedSignature signature, string side)
    {
        QualityMetrics q = signature.Quality;
        var issues = new List<QualityIssue>();

        int shortSide = Math.Min(q.ImageWidth, q.ImageHeight);
        if (shortSide < MinImageSide)
        {
            issues.Add(new QualityIssue(
                side,
                "resolution",
                $"Image is too small to compare ({q.ImageWidth}x{q.ImageHeight} px, " +
                $"the short side must be at least {MinImageSide} px).",
                shortSide,
                MinImageSide));
        }
        else if (q.InkHeight < MinInkHeight)
        {
            issues.Add(new QualityIssue(
                side,
                "resolution",
                $"The signature is too small in the frame (ink height {q.InkHeight} px, " +
                $"at least {MinInkHeight} px are needed).",
                q.InkHeight,
                MinInkHeight));
        }

        if (q.BlurVariance < MinBlurVariance)
        {
            issues.Add(new QualityIssue(
                side,
                "blur",
                $"Image is too blurry to compare (sharpness {q.BlurVariance:F1}, " +
                $"at least {MinBlurVariance:F1} is needed).",
                q.BlurVariance,
                MinBlurVariance));
        }

        if (q.Contrast < MinContrast)
        {
            issues.Add(new QualityIssue(
                side,
                "contrast",
                $"Ink and paper are too close in tone (contrast {q.Contrast:F0}, " +
                $"at least {MinContrast:F0} is needed).",
                q.Contrast,
                MinContrast));
        }

        if (q.BackgroundStdDev > MaxBackgroundStdDev)
        {
            issues.Add(new QualityIssue(
                side,
                "background",
                $"The background is uneven (variation {q.BackgroundStdDev:F0}, " +
                $"up to {MaxBackgroundStdDev:F0} is tolerated) — a shadow or " +
                "textured surface crosses the signature.",
                q.BackgroundStdDev,
                MaxBackgroundStdDev));
        }

        if (q.BorderStdDev > MaxBorderStdDev)
        {
            issues.Add(new QualityIssue(
                side,
                "background",
                $"Lighting changes across the edges of the photo " +
                $"(edge variation {q.BorderStdDev:F0}, up to {MaxBorderStdDev:F0} is tolerated).",
                q.BorderStdDev,
                MaxBorderStdDev));
        }

        if (q.InkRatio < MinInkRatio)
        {
            issues.Add(new QualityIssue(
                side,
                "ink",
                $"Almost no ink was found ({q.InkRatio * 100:F2}% of the frame).",
                q.InkRatio,
                MinInkRatio));
        }
        else if (q.InkRatio > MaxInkRatio)
        {
            issues.Add(new QualityIssue(
                side,
                "ink",
                $"Ink covers {q.InkRatio * 100:F0}% of the frame — this does not " +
                $"look like a signature photo (up to {MaxInkRatio * 100:F0}% is expected).",
                q.InkRatio,
                MaxInkRatio));
        }

        if (q.TouchesBorder)
        {
            issues.Add(new QualityIssue(
                side,
                "edge",
                "The signature touches the edge of the photo, so part of it may " +
                "be cut off.",
                1,
                0));
        }

        return issues;
    }

    /// Human-readable one-liner used by the rescan response.
    public static string Summarise(IEnumerable<QualityIssue> issues)
    {
        QualityIssue? first = issues.FirstOrDefault();
        if (first is null)
        {
            return "The capture could not be used.";
        }

        string extra = issues.Skip(1).Any()
            ? $" (+{issues.Count() - 1} more issue(s))"
            : string.Empty;
        return first.Message + extra;
    }
}
