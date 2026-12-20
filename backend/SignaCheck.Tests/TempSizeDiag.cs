using OpenCvSharp;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;
using Xunit;
using Xunit.Abstractions;

namespace SignaCheck.Tests;

/// TEMPORARY diagnostic: per-side canvas ink widths + exact subscores,
/// used to calibrate the size-normalised shape distance. Delete after use.
public class TempSizeDiagTests(ITestOutputHelper output)
{
    private static int InkWidth(Mat canvas)
    {
        canvas.GetArray(out byte[] pixels);
        int cols = canvas.Cols;
        int min = cols;
        int max = -1;
        for (int i = 0; i < pixels.Length; i++)
        {
            if (pixels[i] == 0)
            {
                continue;
            }

            int x = i % cols;
            if (x < min)
            {
                min = x;
            }

            if (x > max)
            {
                max = x;
            }
        }

        return max >= min ? max - min + 1 : 1;
    }

    [Fact]
    public void Dump_sizes_and_scores()
    {
        foreach (FixturePair pair in Fixtures.All)
        {
            using DecodedImage a = ImageLoader.Load(pair.A);
            using DecodedImage b = ImageLoader.Load(pair.B);
            var normalizer = new SignatureNormalizer();
            using NormalizedSignature na = normalizer.Normalize(a);
            using NormalizedSignature nb = normalizer.Normalize(b);
            int wa = InkWidth(na.Canvas);
            int wb = InkWidth(nb.Canvas);
            ScoreResult s = new SignatureScorer().Score(na, nb);
            output.WriteLine(
                $"{pair.Id} G={pair.Genuine} overall={s.Similarity:F4} " +
                $"shape={s.SubScores.Shape:F4} inkW A={wa} B={wb} " +
                $"mean={(wa + wb) / 2.0:F2} min={Math.Min(wa, wb)} " +
                $"sp={s.SubScores.Spacing:F2} asp={s.SubScores.Aspect:F2} " +
                $"size={s.SubScores.Size:F2} strk={s.SubScores.Stroke:F2} " +
                $"comp={s.SubScores.Components:F2} slant={s.SubScores.Slant:F2}");
        }
    }
}
