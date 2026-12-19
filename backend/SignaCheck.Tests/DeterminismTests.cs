using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// Step 7 — determinism: the same two images must produce byte-identical
/// scores, sub-scores and overlay every time (no clock, no randomness,
/// no iteration-order dependence).
/// </summary>
public class DeterminismTests
{
    [Fact]
    public void Repeated_comparisons_are_identical()
    {
        FixturePair pair = Fixtures.All.First(p => !p.Genuine);
        var service = new ComparisonService();

        ComparisonOutcome first = service.Compare(pair.A, pair.B);
        ComparisonOutcome second = service.Compare(pair.A, pair.B);
        ComparisonOutcome third = service.Compare(pair.A, pair.B);

        Assert.False(first.RescanRequired);
        Assert.Equal(first.SimilarityPercent, second.SimilarityPercent);
        Assert.Equal(first.SimilarityPercent, third.SimilarityPercent);
        Assert.Equal(first.Verdict, second.Verdict);
        Assert.Equal(first.Verdict, third.Verdict);

        ScoreResult a = first.Score!;
        ScoreResult b = second.Score!;
        ScoreResult c = third.Score!;
        Assert.Equal(a.Similarity, b.Similarity);
        Assert.Equal(a.Similarity, c.Similarity);
        Assert.Equal(a.ChamferDistance, c.ChamferDistance);
        Assert.Equal(a.AlignmentDegrees, c.AlignmentDegrees);
        Assert.Equal(a.AlignmentDx, c.AlignmentDx);
        Assert.Equal(a.AlignmentDy, c.AlignmentDy);

        Assert.Equal(
            Convert.ToBase64String(first.OverlayPng!),
            Convert.ToBase64String(third.OverlayPng!));
    }

    [Fact]
    public void Argument_order_does_not_change_the_score()
    {
        // The chamfer is symmetric, so swapping A and B must give the
        // same number (±0.5 rounding on the sub-scores that measure
        // "one against the other" in a fixed direction).
        FixturePair pair = Fixtures.All.First(p => !p.Genuine);
        var service = new ComparisonService();

        ComparisonOutcome ab = service.Compare(pair.A, pair.B);
        ComparisonOutcome ba = service.Compare(pair.B, pair.A);

        Assert.False(ab.RescanRequired);
        Assert.False(ba.RescanRequired);
        Assert.InRange(
            Math.Abs(ab.SimilarityPercent - ba.SimilarityPercent),
            0,
            3);
    }
}
