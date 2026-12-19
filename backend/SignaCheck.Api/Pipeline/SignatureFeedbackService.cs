namespace SignaCheck.Api.Pipeline;

public sealed record FeedbackEntry(string Side, string Text);

/// Step 6 — two strictly separated feedback sections.
///
/// * [Scan] is only ever populated from measurements that actually
///   failed (or nearly failed) the quality gate: no generic photography
///   lecture is handed to a user whose capture is fine.
/// * [Handwriting] is only produced when *both* images passed the gate,
///   and every line names the measured difference and its size. It never
///   guesses at personality, never claims a difference means anything
///   about authenticity, and never tells the writer to change their
///   natural handwriting.
/// </summary>
public sealed record SignatureFeedback(
    IReadOnlyList<FeedbackEntry> Scan,
    IReadOnlyList<FeedbackEntry> Handwriting);

public sealed class SignatureFeedbackService
{
    /// Sub-scores below this are reported as a measured difference.
    public const double DifferenceThreshold = 75;

    public SignatureFeedback Build(
        NormalizedSignature a,
        NormalizedSignature b,
        ScoreResult? score,
        IReadOnlyList<QualityIssue> issuesA,
        IReadOnlyList<QualityIssue> issuesB)
    {
        var scan = new List<FeedbackEntry>();
        scan.AddRange(ScanAdvice(issuesA, "A"));
        scan.AddRange(ScanAdvice(issuesB, "B"));

        // Handwriting advice requires two usable captures *and* an actual
        // score — otherwise the differences would just be artefacts of a
        // bad photo.
        var handwriting = new List<FeedbackEntry>();
        if (score is not null && issuesA.Count == 0 && issuesB.Count == 0)
        {
            handwriting.AddRange(HandwritingAdvice(a, b, score));
        }

        return new SignatureFeedback(scan, handwriting);
    }

    // -------------------------------------------------------------------------
    // Section 1: capture quality (measurement-backed only)
    // -------------------------------------------------------------------------

    private static IEnumerable<FeedbackEntry> ScanAdvice(
        IReadOnlyList<QualityIssue> issues, string side)
    {
        foreach (QualityIssue issue in issues)
        {
            string action = issue.Code switch
            {
                "resolution" => "Move closer to the signature or capture at a " +
                                "higher resolution",
                "blur" => "Retake it in focus: tap to focus, hold steady, and " +
                          "keep the camera parallel to the paper",
                "contrast" => "Add light so the ink stands out clearly from the paper",
                "background" => "Use a plain, evenly lit surface — a shadow or " +
                                "texture crosses the signature",
                "ink" => "Make sure the whole signature is inside the frame",
                "edge" => "Leave a margin around the signature so nothing is cut off",
                _ => "Retake this capture",
            };

            yield return new FeedbackEntry(
                side,
                $"{action}. ({issue.Message})");
        }
    }

    // -------------------------------------------------------------------------
    // Section 2: measured handwriting differences (both captures good)
    // -------------------------------------------------------------------------

    private static IEnumerable<FeedbackEntry> HandwritingAdvice(
        NormalizedSignature a, NormalizedSignature b, ScoreResult score)
    {
        SubScores t = score.SubScores;
        bool any = false;

        if (t.Shape < DifferenceThreshold)
        {
            any = true;
            yield return new FeedbackEntry(
                "AB",
                $"Stroke shape is the biggest measured difference " +
                $"({t.Shape:F0}/100): after aligning the two signatures the " +
                $"strokes still sit about {score.ChamferDistance:F1} px apart on " +
                $"average (worst 10%: {score.Hausdorff90:F1} px), on a comparison " +
                "canvas 720 px wide.");
        }

        if (t.Spacing < DifferenceThreshold)
        {
            any = true;
            double correlation = Math.Max(0, t.Spacing) / 100.0;
            yield return new FeedbackEntry(
                "AB",
                $"Stroke rhythm differs ({t.Spacing:F0}/100): where the ink falls " +
                $"across the signature correlates at {correlation:F2} between the " +
                "two samples (1.00 would be identical placement).");
        }

        if (t.Aspect < DifferenceThreshold)
        {
            any = true;
            double aspectA = SignatureScorer.IntrinsicAspect(a.Canvas);
            double aspectB = SignatureScorer.IntrinsicAspect(b.Canvas);
            yield return new FeedbackEntry(
                "AB",
                $"Proportions differ ({t.Aspect:F0}/100): signature A spreads " +
                $"{aspectA:F1}x as wide as it is tall, signature B {aspectB:F1}x.");
        }

        if (t.Slant < DifferenceThreshold)
        {
            any = true;
            double difference = Math.Abs(
                a.Quality.SlantDegrees - (b.Quality.SlantDegrees -
                    score.AlignmentDegrees));
            yield return new FeedbackEntry(
                "AB",
                $"Writing slant differs ({t.Slant:F0}/100): the strokes lean " +
                $"{difference:F1}° differently between the two samples.");
        }

        if (t.Stroke < DifferenceThreshold)
        {
            any = true;
            double ratio = a.StrokeWidthRelative > 0 && b.StrokeWidthRelative > 0
                ? Math.Max(
                    a.StrokeWidthRelative / b.StrokeWidthRelative,
                    b.StrokeWidthRelative / a.StrokeWidthRelative)
                : 1;
            yield return new FeedbackEntry(
                "AB",
                $"Pen thickness differs ({t.Stroke:F0}/100): strokes are about " +
                $"{ratio:F1}x wider in one sample than the other (measured against " +
                "signature height, so capture distance does not matter).");
        }

        if (t.Components < DifferenceThreshold)
        {
            any = true;
            yield return new FeedbackEntry(
                "AB",
                $"Stroke count differs ({t.Components:F0}/100): one signature is " +
                $"written as {a.ComponentCount} separate marks, the other as " +
                $"{b.ComponentCount}.");
        }

        if (!any)
        {
            yield break;
        }

        // Neutral closer: measurements only, no instruction to change.
        yield return new FeedbackEntry(
            "AB",
            "These numbers describe the two samples that were compared. " +
            "Small differences are normal even when the same person signs " +
            "twice — treat them as context, not as a fault.");
    }
}
