using System.Text;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;
using Xunit.Abstractions;

namespace SignaCheck.Tests;

/// TEMPORARY calibration probe: prints the score and every sub-score for
/// every fixture so weights/thresholds can be set from measurements.
public class ScoreDumpTests
{
    private readonly ITestOutputHelper _output;

    public ScoreDumpTests(ITestOutputHelper output) => _output = output;

    [Fact]
    public void Dump_scores()
    {
        var normalizer = new SignatureNormalizer();
        var scorer = new SignatureScorer();
        var sb = new StringBuilder();
        sb.AppendLine("id   | genu | sim  | shape | spac | asp  | size | strk | comp | slnt | chamfer | align");
        foreach (FixturePair pair in Fixtures.All)
        {
            try
            {
                using DecodedImage a = ImageLoader.Load(pair.A);
                using DecodedImage b = ImageLoader.Load(pair.B);
                using NormalizedSignature na = normalizer.Normalize(a);
                using NormalizedSignature nb = normalizer.Normalize(b);
                ScoreResult s = scorer.Score(na, nb);
                SubScores t = s.SubScores;
                sb.AppendLine(
                    $"{pair.Id,-4} | {(pair.Genuine ? "G" : "D")}    | {s.Similarity,4:F1} | " +
                    $"{t.Shape,5:F1} | {t.Spacing,4:F1} | {t.Aspect,4:F1} | {t.Size,4:F1} | " +
                    $"{t.Stroke,4:F1} | {t.Components,4:F1} | {t.Slant,4:F1} | {s.ChamferDistance,7:F2} | " +
                    $"{s.AlignmentDegrees,5:F1} {s.AlignmentDx,3:F0} {s.AlignmentDy,3:F0}");
            }
            catch (Exception ex)
            {
                sb.AppendLine($"{pair.Id,-4} | EXCEPTION {ex.GetType().Name}: {ex.Message}");
            }
        }

        _output.WriteLine(sb.ToString());
        File.WriteAllText(
            Path.Combine(AppContext.BaseDirectory, "score-dump.txt"), sb.ToString());
    }
}
