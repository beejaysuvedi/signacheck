using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// Phase 6D Step 4 — scale/rotation invariance. A capture of the same
/// signature at another resolution or tilt is still the same signature,
/// so it must not lose points.
///
/// These are the pairs that regressed while the normalizer was being
/// hardened: G05 (rotated −7°) fell to 82.2 because the canonical
/// resample and the canvas fit keyed off the ink-box HEIGHT, which a
/// rotation grows (455 → 507 px) — the two sides were then rendered at
/// different scales; G03 (2× scan) fell to 82.4 because the background
/// estimate was not scale-equivariant (a fixed /8 downsample left the
/// wider strokes of a 2x scan inside the background, which Flatten
/// subtracted along the strokes themselves, reading them ~20% thinner
/// and breaking them into extra components).
///
/// Guards: `dotnet test --filter InvarianceTests`.
public class InvarianceTests
{
    private const double MinimumSimilarity = 93;
    private const double MinimumShape = 90;

    [Theory]
    [InlineData("G02")] // scaled 0.5x
    [InlineData("G03")] // scaled 2x
    [InlineData("G04")] // rotated 5 deg
    [InlineData("G05")] // rotated -7 deg
    public void Scale_and_rotation_copies_of_one_signature_stay_high(string id)
    {
        FixturePair pair = Fixtures.Single(id);
        ScoreResult score = Score(pair);

        Assert.True(
            score.Similarity >= MinimumSimilarity,
            $"{id} ({pair.Description}): {score.Similarity:F1}, " +
            $"at least {MinimumSimilarity} expected");
        Assert.True(
            score.SubScores.Shape >= MinimumShape,
            $"{id} ({pair.Description}): shape {score.SubScores.Shape:F1}, " +
            $"at least {MinimumShape} expected");
    }

    [Fact]
    public void A_two_x_scan_measures_the_same_strokes_and_components()
    {
        // The scale pair must come out of the normalizer as the same
        // signature: the same relative stroke width (the 2x scan reads
        // its strokes in twice the source pixels, so only the relative
        // number can match) and the same component count (it used to
        // fragment into 6-7 pieces where the original is one).
        FixturePair pair = Fixtures.Single("G03");
        using NormalizedSignature a = Normalize(pair.A);
        using NormalizedSignature b = Normalize(pair.B);

        Assert.InRange(
            b.StrokeWidthRelative / a.StrokeWidthRelative, 0.85, 1.15);
        Assert.Equal(a.ComponentCount, b.ComponentCount);
    }

    private static ScoreResult Score(FixturePair pair)
    {
        using NormalizedSignature a = Normalize(pair.A);
        using NormalizedSignature b = Normalize(pair.B);
        return new SignatureScorer().Score(a, b);
    }

    private static NormalizedSignature Normalize(byte[] bytes)
    {
        DecodedImage image = ImageLoader.Load(bytes);
        try
        {
            return new SignatureNormalizer().Normalize(image);
        }
        finally
        {
            image.Dispose();
        }
    }
}
