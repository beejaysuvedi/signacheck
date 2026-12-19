using System.Text;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;
using Xunit.Abstractions;

namespace SignaCheck.Tests;

/// TEMPORARY calibration probe: prints every quality metric for every
/// fixture so the Step 4 thresholds can be set from measurements instead
/// of guesses. Removed once the gate is calibrated.
public class MetricsDumpTests
{
    private readonly ITestOutputHelper _output;

    public MetricsDumpTests(ITestOutputHelper output) => _output = output;

    [Fact]
    public void Dump_quality_metrics()
    {
        var normalizer = new SignatureNormalizer();
        var sb = new StringBuilder();
        sb.AppendLine("id   | side | img        | ink box   | inkRatio | cover | blurVar  | contrast | bgStd | borderStd | stroke | slant | deskew | touch | flip");
        foreach (FixturePair pair in Fixtures.All)
        {
            foreach ((string side, byte[] bytes) in new[] { ("a", pair.A), ("b", pair.B) })
            {
                try
                {
                    using DecodedImage decoded = ImageLoader.Load(bytes);
                    using NormalizedSignature sig = normalizer.Normalize(decoded);
                    QualityMetrics q = sig.Quality;
                    sb.AppendLine(
                        $"{pair.Id,-4} | {side}    | {q.ImageWidth,4}x{q.ImageHeight,-4} | " +
                        $"{q.InkWidth,4}x{q.InkHeight,-4} | {q.InkRatio,6:F4} | {q.Coverage,5:F3} | " +
                        $"{q.BlurVariance,8:F1} | {q.Contrast,8:F1} | {q.BackgroundStdDev,5:F1} | " +
                        $"{q.BorderStdDev,9:F1} | {q.StrokeWidth,6:F1} | {q.SlantDegrees,5:F1} | " +
                        $"{q.DeskewDegrees,6:F1} | {(q.TouchesBorder ? "Y" : ".")}     | {(q.PolarityFlipped ? "Y" : ".")}");
                }
                catch (Exception ex)
                {
                    sb.AppendLine($"{pair.Id,-4} | {side}    | EXCEPTION {ex.GetType().Name}: {ex.Message}");
                }
            }
        }

        _output.WriteLine(sb.ToString());
        File.WriteAllText(
            Path.Combine(AppContext.BaseDirectory, "metrics-dump.txt"), sb.ToString());
    }
}
