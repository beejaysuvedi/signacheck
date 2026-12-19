using System.Text;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// SCRATCH (Phase 6D Step 4): dump sub-scores AND per-side normalizer
/// metrics for the scale/rotation regressions — G03 (scaled 2x: on-device
/// 100 → .NET 91.3) and G05 (rotated -7°: on-device 97 → .NET 82.0) —
/// plus controls G01/G02/G04, to find WHICH term loses points and why
/// (fix the cause, not the threshold).
public class Step4DumpTests
{
    [Fact]
    public void Dump_scale_and_rotation_subscores()
    {
        var service = new ComparisonService();
        var sb = new StringBuilder();
        sb.AppendLine("id    | total | pct | shape  spacing aspect size   stroke comp  slant | deg dx  dy  chamfer haus90");
        foreach (string id in new[] { "G01", "G02", "G03", "G04", "G05" })
        {
            FixturePair p = Fixtures.Single(id);
            ComparisonOutcome o = service.Compare(p.A, p.B);
            if (o.Score is null)
            {
                sb.AppendLine($"{id,-5} | GATE REJECT: {o.RescanReason}");
                sb.AppendLine($"      A: {Side(p.A)}");
                sb.AppendLine($"      B: {Side(p.B)}");
                continue;
            }

            ScoreResult s = o.Score;
            SubScores u = s.SubScores;
            sb.AppendLine(
                $"{id,-5} | {s.Similarity,5:F1} | {o.SimilarityPercent,3} | " +
                $"{u.Shape,6:F1} {u.Spacing,7:F1} {u.Aspect,6:F1} {u.Size,5:F1} " +
                $"{u.Stroke,6:F1} {u.Components,5:F1} {u.Slant,5:F1} | " +
                $"{s.AlignmentDegrees,3} {s.AlignmentDx,3} {s.AlignmentDy,3} " +
                $"{s.ChamferDistance,7:F3} {s.Hausdorff90,7:F3}   ({p.Description})");
            sb.AppendLine($"      A: {Side(p.A)}");
            sb.AppendLine($"      B: {Side(p.B)}");
        }

        throw new Xunit.Sdk.XunitException(sb.ToString());
    }

    private static string Side(byte[] bytes)
    {
        using DecodedImage decoded = ImageLoader.Load(bytes);
        using NormalizedSignature n = new SignatureNormalizer().Normalize(decoded);
        QualityMetrics q = n.Quality;
        return
            $"comp={n.ComponentCount,3} strokePx={q.StrokeWidth,5:F1} " +
            $"strokeRel={n.StrokeWidthRelative:F3} ink={q.InkWidth}x{q.InkHeight} " +
            $"frame={q.ImageWidth}x{q.ImageHeight} slant={q.SlantDegrees:F1} " +
            $"deskew={q.DeskewDegrees:F1} inkRatio={q.InkRatio:F3}";
    }
}
