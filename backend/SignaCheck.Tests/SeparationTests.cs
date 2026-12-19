using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// Step 5 — calibration check: on the labelled fixture set every genuine
/// pair must land in the match zone and every different pair below it.
/// These are the numbers the verdict threshold is calibrated against.
/// </summary>
public class SeparationTests
{
    private static ScoreResult Score(FixturePair pair)
    {
        using DecodedImage a = ImageLoader.Load(pair.A);
        using DecodedImage b = ImageLoader.Load(pair.B);
        var normalizer = new SignatureNormalizer();
        using NormalizedSignature na = normalizer.Normalize(a);
        using NormalizedSignature nb = normalizer.Normalize(b);
        return new SignatureScorer().Score(na, nb);
    }

    [Fact]
    public void Every_genuine_pair_meets_the_match_threshold()
    {
        var failures = new List<string>();
        foreach (FixturePair pair in Fixtures.All.Where(p => p.Genuine))
        {
            double similarity = Score(pair).Similarity;
            if (similarity < ComparisonService.MatchThreshold)
            {
                failures.Add($"{pair.Id} ({pair.Description}): {similarity:F1}");
            }
        }

        Assert.True(
            failures.Count == 0,
            "Genuine pairs below the match threshold:\n" + string.Join("\n", failures));
    }

    [Fact]
    public void Every_different_pair_sits_below_the_match_threshold()
    {
        var failures = new List<string>();
        foreach (FixturePair pair in Fixtures.All.Where(p => !p.Genuine))
        {
            double similarity = Score(pair).Similarity;
            if (similarity >= ComparisonService.MatchThreshold)
            {
                failures.Add($"{pair.Id} ({pair.Description}): {similarity:F1}");
            }
        }

        Assert.True(
            failures.Count == 0,
            "Different pairs falsely in the match zone:\n" + string.Join("\n", failures));
    }

    [Fact]
    public void Genuine_and_different_scores_are_separated()
    {
        double worstGenuine = Fixtures.All
            .Where(p => p.Genuine)
            .Select(p => Score(p).Similarity)
            .Min();
        double bestDifferent = Fixtures.All
            .Where(p => !p.Genuine)
            .Select(p => Score(p).Similarity)
            .Max();

        Assert.True(
            worstGenuine > bestDifferent,
            $"No separation: worst genuine {worstGenuine:F1} vs " +
            $"best different {bestDifferent:F1}");

        // The gap must be wide enough that a couple of points of natural
        // variation cannot flip a verdict.
        Assert.True(
            worstGenuine - bestDifferent >= 5,
            $"Gap too tight: {worstGenuine - bestDifferent:F1} points");
    }

    [Fact]
    public void Shape_subscore_alone_separates_the_classes()
    {
        // The cap rule makes shape dominant, so it must carry the
        // separation on its own too — otherwise a high non-shape score
        // could carry a different signature over the line.
        double worstShape = Fixtures.All
            .Where(p => p.Genuine)
            .Select(p => Score(p).SubScores.Shape)
            .Min();
        double bestShape = Fixtures.All
            .Where(p => !p.Genuine)
            .Select(p => Score(p).SubScores.Shape)
            .Max();

        Assert.True(
            worstShape > bestShape,
            $"Shape does not separate: genuine min {worstShape:F1} vs " +
            $"different max {bestShape:F1}");
    }

    [Fact]
    public void Blank_space_cannot_raise_a_score()
    {
        // Padding a genuinely different signature with white space must
        // not make it look more alike: every term is ink-only.
        FixturePair different = Fixtures.All.First(p => !p.Genuine);
        using DecodedImage a = ImageLoader.Load(different.A);
        using DecodedImage b = ImageLoader.Load(different.B);
        var normalizer = new SignatureNormalizer();
        using NormalizedSignature na = normalizer.Normalize(a);
        using NormalizedSignature nb = normalizer.Normalize(b);
        double before = new SignatureScorer().Score(na, nb).Similarity;

        // Widen B's canvas with empty margin (same ink, more paper).
        using DecodedImage padded = Padding.Pad(different.B, 120);
        using NormalizedSignature paddedB = normalizer.Normalize(padded);
        double after = new SignatureScorer().Score(na, paddedB).Similarity;

        Assert.True(
            after <= before + 1.0,
            $"Padding raised the score from {before:F1} to {after:F1}");
    }
}

/// Adds a white margin around an image without touching its ink.
file static class Padding
{
    public static DecodedImage Pad(byte[] png, int margin)
    {
        using OpenCvSharp.Mat source = OpenCvSharp.Cv2.ImDecode(
            png, OpenCvSharp.ImreadModes.Unchanged);
        var padded = new OpenCvSharp.Mat(
            source.Rows + margin * 2,
            source.Cols + margin * 2,
            source.Type(),
            OpenCvSharp.Scalar.White);
        source.CopyTo(
            padded[
                new OpenCvSharp.Rect(margin, margin, source.Cols, source.Rows)]);
        OpenCvSharp.Cv2.ImEncode(".png", padded, out byte[] bytes);
        padded.Dispose();
        return SignaCheck.Api.Imaging.ImageLoader.Load(bytes);
    }
}
