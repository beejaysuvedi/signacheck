using System.Security.Cryptography;
using System.Text;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;
using OpenCvSharp;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

var builder = WebApplication.CreateBuilder(args);

// --- Step 6: transport limits --------------------------------------------
// A comparison POST carries two base64 images (base64 inflates raw bytes
// by 4/3). A phone photo is ~2 MB, so 8 MB of decoded image per side is
// generous headroom; the 24 MB body cap stops a client from making the
// server buffer more than two such images plus JSON overhead.
builder.WebHost.ConfigureKestrel(options =>
    options.Limits.MaxRequestBodySize = ApiLimits.MaxBodyBytes);

builder.Services.AddSingleton<ComparisonService>();

// Rate-limit settings are filled from configuration *after* the app is
// built (all configuration sources are only assembled then) and read by
// the limiter policy itself when a request arrives.
RateLimitSettings rateLimit = new();
builder.Services.AddSingleton(rateLimit);

builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy("compare", httpContext =>
        RateLimitPartition.GetFixedWindowLimiter(
            httpContext.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = rateLimit.PerMinute,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
            }));
    options.OnRejected = async (context, cancellationToken) =>
    {
        context.HttpContext.Response.Headers["Retry-After"] = "60";
        await context.HttpContext.Response.WriteAsJsonAsync(
            new
            {
                code = "rate_limited",
                message = "Too many comparisons from this client; retry in a minute.",
            },
            cancellationToken);
    };
});

var app = builder.Build();
app.UseRateLimiter();

// --- Step 6: configuration, auth ------------------------------------------
// Read from the built app: environment variables, appsettings and any
// test-injected sources are all present only at this point.
IConfiguration config = app.Configuration;

// SIGNACHECK_RATE_LIMIT overrides the default of 30 comparisons/minute
// per client IP (applied to /api/compare only; /api/health stays open
// for load-balancer probes).
rateLimit.PerMinute = int.TryParse(
    config["SIGNACHECK_RATE_LIMIT"], out int configured) ? configured : 30;

// Set SIGNACHECK_API_USER and SIGNACHECK_API_PASS (environment variables)
// to require HTTP Basic credentials on /api/compare. When either value is
// missing the endpoint runs open and a warning is logged, so development
// and the test suites are unaffected.
string? apiUser = config["SIGNACHECK_API_USER"];
string? apiPass = config["SIGNACHECK_API_PASS"];
bool requireAuth =
    !string.IsNullOrWhiteSpace(apiUser) && !string.IsNullOrWhiteSpace(apiPass);

if (!requireAuth)
{
    app.Logger.LogWarning(
        "SIGNACHECK_API_USER / SIGNACHECK_API_PASS are not both set — " +
        "/api/compare accepts unauthenticated requests.");
}
else
{
    string expectedUser = apiUser!;
    string expectedPass = apiPass!;
    app.Use(async (context, next) =>
    {
        if (context.Request.Path.StartsWithSegments("/api/compare") &&
            !IsAuthorized(
                context.Request.Headers.Authorization.ToString(),
                expectedUser,
                expectedPass))
        {
            context.Response.Headers["WWW-Authenticate"] =
                "Basic realm=\"SignaCheck\", charset=\"UTF-8\"";
            context.Response.StatusCode = StatusCodes.Status401Unauthorized;
            await context.Response.WriteAsJsonAsync(new
            {
                code = "unauthorized",
                message = "Valid Basic credentials are required.",
            });
            return;
        }

        await next();
    });
}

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
        int status = ex.Error switch
        {
            ImageLoadError.Blank => StatusCodes.Status422UnprocessableEntity,
            ImageLoadError.Oversized => StatusCodes.Status413PayloadTooLarge,
            _ => StatusCodes.Status400BadRequest,
        };
        return Results.Json(new { code = ex.Code, message = ex.Message }, statusCode: status);
    }
    catch (FormatException)
    {
        return Results.Json(
            new { code = "unreadable", message = "The image payload is not valid base64." },
            statusCode: StatusCodes.Status400BadRequest);
    }
}).RequireRateLimiting("compare");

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

/// Validates an `Authorization: Basic <base64 user:pass>` header against
/// the configured credentials. Both values are hashed first so the
/// comparison stays constant-time even when the lengths differ.
static bool IsAuthorized(string? header, string expectedUser, string expectedPass)
{
    const string prefix = "Basic ";
    if (string.IsNullOrEmpty(header) ||
        !header.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
    {
        return false;
    }

    byte[] decoded;
    try
    {
        decoded = Convert.FromBase64String(header[prefix.Length..].Trim());
    }
    catch (FormatException)
    {
        return false;
    }

    string credentials;
    try
    {
        credentials = Encoding.UTF8.GetString(decoded);
    }
    catch (ArgumentException)
    {
        return false;
    }

    int colon = credentials.IndexOf(':');
    string user = colon >= 0 ? credentials[..colon] : credentials;
    string pass = colon >= 0 ? credentials[(colon + 1)..] : string.Empty;

    byte[] userHash = SHA256.HashData(Encoding.UTF8.GetBytes(user));
    byte[] passHash = SHA256.HashData(Encoding.UTF8.GetBytes(pass));
    return
        CryptographicOperations.FixedTimeEquals(
            userHash, SHA256.HashData(Encoding.UTF8.GetBytes(expectedUser))) &&
        CryptographicOperations.FixedTimeEquals(
            passHash, SHA256.HashData(Encoding.UTF8.GetBytes(expectedPass)));
}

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

    // Cap the encoded length first: an oversized payload must be rejected
    // before Convert.FromBase64String allocates it (base64 length for
    // MaxImageBytes raw bytes is ceil(n / 3) * 4, padding included).
    long maxEncodedLength = ((long)ApiLimits.MaxImageBytes + 2) / 3 * 4;
    if (payload.Length > maxEncodedLength)
    {
        throw new ImageLoadException(
            ImageLoadError.Oversized,
            $"{field} exceeds the {ApiLimits.MaxImageBytes / (1024 * 1024)} MB limit.");
    }

    try
    {
        byte[] bytes = Convert.FromBase64String(payload);
        if (bytes.Length == 0)
        {
            throw new ImageLoadException(ImageLoadError.Empty, $"{field} is empty.");
        }

        if (bytes.Length > ApiLimits.MaxImageBytes)
        {
            throw new ImageLoadException(
                ImageLoadError.Oversized,
                $"{field} exceeds the {ApiLimits.MaxImageBytes / (1024 * 1024)} MB limit.");
        }

        return bytes;
    }
    catch (FormatException)
    {
        throw new ImageLoadException(
            ImageLoadError.Unreadable, $"{field} is not valid base64 image data.");
    }
}

/// Transport limits for the HTTP surface (Step 6).
public static class ApiLimits
{
    /// Max decoded bytes for one image side of a comparison.
    public const int MaxImageBytes = 8 * 1024 * 1024;

    /// Max request body: two base64 images plus JSON overhead.
    public const long MaxBodyBytes = 24L * 1024 * 1024;
}

/// Rate-limit settings, filled from configuration after the app is built
/// and read by the limiter policy when a request arrives (Step 6).
public sealed class RateLimitSettings
{
    /// Comparisons allowed per client IP per minute.
    public int PerMinute { get; set; } = 30;
}

/// Exposed for WebApplicationFactory-based integration tests.
public partial class Program;

public sealed record CompareRequest(string? ImageA, string? ImageB);
