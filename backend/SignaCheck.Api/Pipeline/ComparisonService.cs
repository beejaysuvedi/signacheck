using OpenCvSharp;
using SignaCheck.Api.Imaging;

namespace SignaCheck.Api.Pipeline;

/// Everything one comparison produced, ready to serialise.
public sealed record ComparisonOutcome(
    bool RescanRequired,
    string? RescanReason,
    ScoreResult? Score,
    FrameMetrics? Frame,
    string Verdict,
    string Confidence,
    int SimilarityPercent,
    IReadOnlyList<QualityIssue> IssuesA,
    IReadOnlyList<QualityIssue> IssuesB,
    SignatureFeedback Feedback,
    byte[]? OverlayPng);

/// Frame-level numbers the Flutter results screen displays next to the
/// score: each signature's intrinsic proportion and where its ink sits
/// inside the original frame (the "position difference" metric).
public sealed record FrameMetrics(
    double AspectA,
    double AspectB,
    double CentroidOffsetX,
    double CentroidOffsetY);

/// Orchestrates Step 3 → 6: normalise both images identically, gate each
/// one on its own measurements, score the pair, and build the two
/// feedback sections.
///
/// Verdict thresholds are calibrated on the fixture set (after the
/// alignment-search fix: genuine pairs score >= 82.0, different pairs
/// <= 74.0 — midpoint 78.0):
///  * >= 90 "Very similar", >= 78 "Similar" (the match zone),
///    >= 55 "Somewhat similar", otherwise "Different".
/// Confidence is "high" when the score sits clearly away from the 78
/// match threshold and "medium" when it is within 6 points of it — the
/// two pairs closest to the line (worst genuine 82.0, best different
/// 74.0) are exactly the ones reported as medium.
/// </summary>
public sealed class ComparisonService
{
    public const double MatchThreshold = 78.0;
    public const double VerySimilarThreshold = 90.0;
    public const double SomewhatSimilarThreshold = 55.0;
    public const double ConfidenceMargin = 6.0;

    private readonly SignatureNormalizer _normalizer = new();
    private readonly SignatureScorer _scorer = new();
    private readonly SignatureFeedbackService _feedbackService = new();

    public ComparisonOutcome Compare(byte[] imageA, byte[] imageB)
    {
        using DecodedImage decodedA = ImageLoader.Load(imageA);
        using DecodedImage decodedB = ImageLoader.Load(imageB);
        using NormalizedSignature a = _normalizer.Normalize(decodedA);
        using NormalizedSignature b = _normalizer.Normalize(decodedB);

        IReadOnlyList<QualityIssue> issuesA = ImageQualityGate.Check(a, "A");
        IReadOnlyList<QualityIssue> issuesB = ImageQualityGate.Check(b, "B");

        SignatureFeedback feedbackOnly =
            _feedbackService.Build(a, b, null, issuesA, issuesB);

        if (issuesA.Count > 0 || issuesB.Count > 0)
        {
            var all = issuesA.Concat(issuesB).ToList();
            return new ComparisonOutcome(
                RescanRequired: true,
                RescanReason: ImageQualityGate.Summarise(all),
                Score: null,
                Frame: null,
                Verdict: "Rescan needed",
                Confidence: "low",
                SimilarityPercent: 0,
                IssuesA: issuesA,
                IssuesB: issuesB,
                Feedback: feedbackOnly,
                OverlayPng: null);
        }

        ScoreResult score = _scorer.Score(a, b);
        SignatureFeedback feedback =
            _feedbackService.Build(a, b, score, issuesA, issuesB);

        byte[] overlay = OverlayBuilder.Build(
            a.Canvas, b.Canvas,
            score.AlignmentDegrees, score.AlignmentDx, score.AlignmentDy);

        // Frame metrics are measured on the *original* frames (not the
        // aligned canvases): "position difference" means where each
        // signature sat in its own photo, before any correction.
        (double centroidAx, double centroidAy) = InkCentroid(a);
        (double centroidBx, double centroidBy) = InkCentroid(b);
        var frame = new FrameMetrics(
            AspectA: Math.Round(SignatureScorer.IntrinsicAspect(a.Canvas), 3),
            AspectB: Math.Round(SignatureScorer.IntrinsicAspect(b.Canvas), 3),
            CentroidOffsetX: Math.Round(centroidBx - centroidAx, 4),
            CentroidOffsetY: Math.Round(centroidBy - centroidAy, 4));

        double similarity = score.Similarity;
        string verdict = similarity >= VerySimilarThreshold ? "Very similar"
            : similarity >= MatchThreshold ? "Similar"
            : similarity >= SomewhatSimilarThreshold ? "Somewhat similar"
            : "Different";

        string confidence =
            Math.Abs(similarity - MatchThreshold) >= ConfidenceMargin
                ? "high"
                : "medium";

        return new ComparisonOutcome(
            RescanRequired: false,
            RescanReason: null,
            Score: score,
            Frame: frame,
            Verdict: verdict,
            Confidence: confidence,
            SimilarityPercent: (int)Math.Round(similarity),
            IssuesA: issuesA,
            IssuesB: issuesB,
            Feedback: feedback,
            OverlayPng: overlay);
    }

    /// Centre of the ink in the original frame, as a fraction of the
    /// frame's width/height (0..1). Measured on the source-frame mask so
    /// the value describes how the signature was captured, not how the
    /// canvas was fitted.
    private static (double X, double Y) InkCentroid(NormalizedSignature signature)
    {
        Mat mask = signature.Binary;
        mask.GetArray(out byte[] pixels);
        int cols = mask.Cols;
        int rows = mask.Rows;

        double sumX = 0;
        double sumY = 0;
        int count = 0;
        for (int i = 0; i < pixels.Length; i++)
        {
            if (pixels[i] == 0)
            {
                continue;
            }

            sumX += i % cols;
            sumY += i / cols;
            count++;
        }

        if (count == 0)
        {
            return (0.5, 0.5);
        }

        return (sumX / count / cols, sumY / count / rows);
    }
}
