using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// Step 6 — the two feedback sections must stay strictly separated:
/// capture advice only from measurements that actually failed, and
/// handwriting advice only when both captures are good, always quoting
/// the measured difference — never personality, never "change your
/// signature".
/// </summary>
public class FeedbackTests
{
    private static readonly string[] ForbiddenPhrases =
    [
        "personality",
        "character",
        "honest",
        "trustworth",
        "forgery",
        "fake",
        "should sign",
        "change your",
        "try to write",
        "more consistent",
    ];

    private static (NormalizedSignature A, NormalizedSignature B, ScoreResult Score)
        ScorePair(FixturePair pair)
    {
        using DecodedImage a = ImageLoader.Load(pair.A);
        using DecodedImage b = ImageLoader.Load(pair.B);
        var normalizer = new SignatureNormalizer();
        NormalizedSignature na = normalizer.Normalize(a);
        NormalizedSignature nb = normalizer.Normalize(b);
        ScoreResult score = new SignatureScorer().Score(na, nb);
        return (na, nb, score);
    }

    [Fact]
    public void Good_captures_produce_no_scan_advice()
    {
        FixturePair pair = Fixtures.All.First(p => p.Genuine);
        (NormalizedSignature a, NormalizedSignature b, ScoreResult score) = ScorePair(pair);

        SignatureFeedback feedback = new SignatureFeedbackService()
            .Build(a, b, score, [], []);

        Assert.Empty(feedback.Scan);
    }

    [Fact]
    public void Failed_quality_produces_scan_advice_and_no_handwriting_advice()
    {
        FixturePair pair = Fixtures.All.First(p => p.Genuine);
        (NormalizedSignature a, NormalizedSignature b, ScoreResult score) = ScorePair(pair);

        var issues = new List<QualityIssue>
        {
            new("A", "blur", "Image is too blurry to compare (sharpness 1.0, at least 2.0 is needed).", 1.0, 2.0),
        };

        SignatureFeedback feedback = new SignatureFeedbackService()
            .Build(a, b, score, issues, []);

        Assert.Single(feedback.Scan);
        Assert.Contains("focus", feedback.Scan[0].Text, StringComparison.OrdinalIgnoreCase);
        // The measurement is quoted back to the user.
        Assert.Contains("1.0", feedback.Scan[0].Text);
        // A bad capture must not be dressed up as handwriting advice.
        Assert.Empty(feedback.Handwriting);
    }

    [Fact]
    public void Handwriting_advice_quotes_measured_differences()
    {
        // A pair with real measured differences (natural variation).
        FixturePair pair = Fixtures.All
            .Where(p => p.Genuine)
            .Select(p => (Pair: p, Score: ScorePair(p).Score.Similarity))
            .OrderBy(x => x.Score)
            .First().Pair;
        (NormalizedSignature a, NormalizedSignature b, ScoreResult score) = ScorePair(pair);

        SignatureFeedback feedback = new SignatureFeedbackService()
            .Build(a, b, score, [], []);

        Assert.Empty(feedback.Scan);
        Assert.NotEmpty(feedback.Handwriting);

        foreach (FeedbackEntry entry in feedback.Handwriting)
        {
            // Every line that reports a difference must name a number
            // (score out of 100, pixels, degrees or a ratio). The one
            // exception is the closing disclaimer, which deliberately
            // carries no measurement because it makes no claim.
            if (entry.Text.Contains("treat them as context"))
            {
                continue;
            }

            Assert.True(
                entry.Text.Any(char.IsDigit),
                "Feedback without a measurement: " + entry.Text);
        }

        string all = string.Join("\n", feedback.Handwriting.Select(e => e.Text));
        foreach (string phrase in ForbiddenPhrases)
        {
            Assert.DoesNotContain(phrase, all, StringComparison.OrdinalIgnoreCase);
        }
    }

    [Fact]
    public void Identical_signatures_produce_no_difference_advice()
    {
        FixturePair pair = Fixtures.Single("G01");
        (NormalizedSignature a, NormalizedSignature b, ScoreResult score) = ScorePair(pair);

        SignatureFeedback feedback = new SignatureFeedbackService()
            .Build(a, b, score, [], []);

        Assert.Empty(feedback.Scan);
        // Nothing to report: the measured differences are all ~100/100.
        Assert.DoesNotContain(feedback.Handwriting, e => e.Text.Contains("/100"));
    }
}
