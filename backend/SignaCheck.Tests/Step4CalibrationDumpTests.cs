using System.Text;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// SCRATCH (Phase 6D Step 4): the whole labelled set as one table —
/// score and every sub-score per pair — so a normalizer change can be
/// compared against the baseline run side by side (run it, then run it
/// again on the stashed baseline and diff the two tables).
public class Step4CalibrationDumpTests
{
    [Fact]
    public void Dump_every_pair()
    {
        var service = new ComparisonService();
        var sb = new StringBuilder();
        sb.AppendLine("id    | gen | total | shape  spacing aspect size   stroke comp  slant | A: ink/box/comp/strk        | B: ink/box/comp/strk");
        foreach (FixturePair p in Fixtures.All)
        {
            ComparisonOutcome o = service.Compare(p.A, p.B);
            if (o.Score is null)
            {
                sb.AppendLine($"{p.Id,-5} | {(p.Genuine ? "G" : "D")}   | GATE REJECT: {o.RescanReason}");
                continue;
            }

            ScoreResult s = o.Score;
            SubScores u = s.SubScores;
            sb.AppendLine(
                $"{p.Id,-5} | {(p.Genuine ? "G" : "D")}   | {s.Similarity,5:F1} | " +
                $"{u.Shape,6:F1} {u.Spacing,7:F1} {u.Aspect,6:F1} {u.Size,5:F1} " +
                $"{u.Stroke,6:F1} {u.Components,5:F1} {u.Slant,5:F1} | " +
                $"{Side(p.A),-26} | {Side(p.B),-26} | {p.Description}");
        }

        throw new Xunit.Sdk.XunitException(sb.ToString());
    }

    private static string Side(byte[] bytes)
    {
        using DecodedImage decoded = ImageLoader.Load(bytes);
        using NormalizedSignature n = new SignatureNormalizer().Normalize(decoded);
        QualityMetrics q = n.Quality;
        return
            $"ink={q.InkWidth}x{q.InkHeight} box={n.InkBox.Width}x{n.InkBox.Height} " +
            $"comp={n.ComponentCount} strk={n.StrokeWidthRelative:F3}";
    }
}
