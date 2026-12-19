using OpenCvSharp;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddSingleton<ComparisonService>();
var app = builder.Build();

app.MapGet("/api/health", () => Results.Ok(new
{
    status = "ok",
    opencv = Cv2.GetVersionString(),
}));

app.MapPost("/api/compare", (CompareRequest request, ComparisonService service) =>
{
    try
    {
        byte[] imageA = DecodeBase64Image(request.ImageA, "imageA");
        byte[] imageB = DecodeBase64Image(request.ImageB, "imageB");
        ComparisonOutcome outcome = service.Compare(imageA, imageB);

        if (outcome.RescanRequired)
        {
            return Results.Json(new
            {
                status = "rescan_required",
                rescanReason = outcome.RescanReason,
                quality = new
                {
                    a = outcome.IssuesA.Select(IssueDto),
                    b = outcome.IssuesB.Select(IssueDto),
                },
                feedback = new
                {
                    scan = outcome.Feedback.Scan.Select(EntryDto),
                    handwriting = Array.Empty<object>(),
                },
            }, statusCode: StatusCodes.Status422UnprocessableEntity);
        }

        ScoreResult score = outcome.Score!;
        return Results.Ok(new
        {
            status = "ok",
            similarity = Math.Round(score.Similarity / 100.0, 4),
            similarityPercent = outcome.SimilarityPercent,
            verdict = outcome.Verdict,
            confidence = outcome.Confidence,
            subScores = new
            {
                shape = score.SubScores.Shape,
                spacing = score.SubScores.Spacing,
                aspect = score.SubScores.Aspect,
                size = score.SubScores.Size,
                stroke = score.SubScores.Stroke,
                components = score.SubScores.Components,
                slant = score.SubScores.Slant,
            },
            alignment = new
            {
                degrees = score.AlignmentDegrees,
                dx = score.AlignmentDx,
                dy = score.AlignmentDy,
                chamfer = score.ChamferDistance,
                hausdorff90 = score.Hausdorff90,
            },
            frame = outcome.Frame is null
                ? null
                : new
                {
                    aspectA = outcome.Frame.AspectA,
                    aspectB = outcome.Frame.AspectB,
                    centroidOffsetX = outcome.Frame.CentroidOffsetX,
                    centroidOffsetY = outcome.Frame.CentroidOffsetY,
                    sizeDelta = Math.Round(1 - score.SubScores.Size / 100.0, 4),
                    positionDelta = Math.Min(
                        1,
                        Math.Round(
                            Math.Sqrt(
                                outcome.Frame.CentroidOffsetX *
                                    outcome.Frame.CentroidOffsetX +
                                outcome.Frame.CentroidOffsetY *
                                    outcome.Frame.CentroidOffsetY),
                            4)),
                },
            feedback = new
            {
                scan = outcome.Feedback.Scan.Select(EntryDto),
                handwriting = outcome.Feedback.Handwriting.Select(EntryDto),
            },
            overlayPng = outcome.OverlayPng is null
                ? null
                : Convert.ToBase64String(outcome.OverlayPng),
        });
    }
    catch (ImageLoadException ex)
    {
        int status = ex.Error == ImageLoadError.Blank
            ? StatusCodes.Status422UnprocessableEntity
            : StatusCodes.Status400BadRequest;
        return Results.Json(new { code = ex.Code, message = ex.Message }, statusCode: status);
    }
    catch (FormatException)
    {
        return Results.Json(
            new { code = "unreadable", message = "The image payload is not valid base64." },
            statusCode: StatusCodes.Status400BadRequest);
    }
});

app.Run();

static object IssueDto(QualityIssue issue) => new
{
    side = issue.Side,
    code = issue.Code,
    message = issue.Message,
    value = Math.Round(issue.Value, 3),
    threshold = Math.Round(issue.Threshold, 3),
};

static object EntryDto(FeedbackEntry entry) => new
{
    side = entry.Side,
    text = entry.Text,
};

static byte[] DecodeBase64Image(string? value, string field)
{
    if (string.IsNullOrWhiteSpace(value))
    {
        throw new ImageLoadException(ImageLoadError.Empty, $"{field} is required.");
    }

    string payload = value.Trim();
    int comma = payload.IndexOf(',');
    if (payload.StartsWith("data:", StringComparison.OrdinalIgnoreCase) && comma > 0)
    {
        payload = payload[(comma + 1)..];
    }

    try
    {
        byte[] bytes = Convert.FromBase64String(payload);
        if (bytes.Length == 0)
        {
            throw new ImageLoadException(ImageLoadError.Empty, $"{field} is empty.");
        }

        return bytes;
    }
    catch (FormatException)
    {
        throw new ImageLoadException(
            ImageLoadError.Unreadable, $"{field} is not valid base64 image data.");
    }
}

/// Exposed for WebApplicationFactory-based integration tests.
public partial class Program;

public sealed record CompareRequest(string? ImageA, string? ImageB);
