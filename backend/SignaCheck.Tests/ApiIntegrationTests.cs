using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc.Testing;

namespace SignaCheck.Tests;

/// Step 7 — Flutter-to-.NET contract: the HTTP surface the Flutter app
/// will call, exercised end to end through the real pipeline.
/// </summary>
public class ApiIntegrationTests : IClassFixture<WebApplicationFactory<Program>>
{
    private readonly HttpClient _client;

    public ApiIntegrationTests(WebApplicationFactory<Program> factory)
    {
        _client = factory.CreateClient();
    }

    private static string B64(byte[] bytes) => Convert.ToBase64String(bytes);

    private async Task<JsonDocument> CompareAsync(byte[] a, byte[] b)
    {
        using HttpResponseMessage response = await _client.PostAsJsonAsync(
            "/api/compare",
            new { imageA = B64(a), imageB = B64(b) });
        string body = await response.Content.ReadAsStringAsync();
        return JsonDocument.Parse(body);
    }

    [Fact]
    public async Task Health_endpoint_reports_the_opencv_version()
    {
        using HttpResponseMessage response = await _client.GetAsync("/api/health");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);

        using JsonDocument doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal("ok", doc.RootElement.GetProperty("status").GetString());
        Assert.False(
            string.IsNullOrWhiteSpace(doc.RootElement.GetProperty("opencv").GetString()));
    }

    [Fact]
    public async Task Genuine_pair_returns_a_confident_match()
    {
        FixturePair pair = Fixtures.All.First(p => p.Genuine);
        using JsonDocument doc = await CompareAsync(pair.A, pair.B);
        JsonElement root = doc.RootElement;

        Assert.Equal("ok", root.GetProperty("status").GetString());
        Assert.True(root.GetProperty("similarity").GetDouble() >= 0.78);
        Assert.Equal("high", root.GetProperty("confidence").GetString());
        Assert.Contains(
            root.GetProperty("verdict").GetString()!,
            new[] { "Very similar", "Similar" });

        JsonElement subScores = root.GetProperty("subScores");
        foreach (string name in new[]
                 {
                     "shape", "spacing", "aspect", "size",
                     "stroke", "components", "slant",
                 })
        {
            Assert.True(subScores.TryGetProperty(name, out _), "missing sub-score " + name);
        }

        // Overlay must be decodable PNG bytes.
        byte[] overlay = Convert.FromBase64String(
            root.GetProperty("overlayPng").GetString()!);
        Assert.True(overlay.Length > 100);
        Assert.Equal(0x89, overlay[0]);
        Assert.Equal(0x50, overlay[1]);
    }

    [Fact]
    public async Task Different_pair_is_reported_as_different()
    {
        FixturePair pair = Fixtures.All.First(p => !p.Genuine);
        using JsonDocument doc = await CompareAsync(pair.A, pair.B);
        JsonElement root = doc.RootElement;

        Assert.Equal("ok", root.GetProperty("status").GetString());
        Assert.True(
            root.GetProperty("similarity").GetDouble() < 0.78,
            "different signature landed in the match zone: " +
            root.GetProperty("similarity").GetDouble());
        Assert.Equal("Different", root.GetProperty("verdict").GetString());
    }

    [Fact]
    public async Task Blank_image_returns_422_with_the_blank_code()
    {
        byte[] white;
        using (var mat = new OpenCvSharp.Mat(
                   200, 400, OpenCvSharp.MatType.CV_8UC1, OpenCvSharp.Scalar.White))
        {
            OpenCvSharp.Cv2.ImEncode(".png", mat, out white);
        }

        FixturePair genuine = Fixtures.All.First(p => p.Genuine);
        using HttpResponseMessage response = await _client.PostAsJsonAsync(
            "/api/compare",
            new { imageA = B64(white), imageB = B64(genuine.B) });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        using JsonDocument doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal("blank", doc.RootElement.GetProperty("code").GetString());
    }

    [Fact]
    public async Task Garbage_bytes_return_400_unsupported_format()
    {
        byte[] junk = Encoding.UTF8.GetBytes("this is not an image at all");
        FixturePair genuine = Fixtures.All.First(p => p.Genuine);

        using HttpResponseMessage response = await _client.PostAsJsonAsync(
            "/api/compare",
            new { imageA = B64(junk), imageB = B64(genuine.B) });

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        using JsonDocument doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal("unsupported_format", doc.RootElement.GetProperty("code").GetString());
    }

    [Fact]
    public async Task Missing_image_returns_400_empty()
    {
        FixturePair genuine = Fixtures.All.First(p => p.Genuine);
        using HttpResponseMessage response = await _client.PostAsJsonAsync(
            "/api/compare",
            new { imageB = B64(genuine.B) });

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        using JsonDocument doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal("empty", doc.RootElement.GetProperty("code").GetString());
    }

    [Fact]
    public async Task Degraded_capture_returns_rescan_required_with_a_reason()
    {
        // Severe defocus of a genuine fixture: the same signature, but
        // measurably unusable — the API must refuse to score it.
        using var source = OpenCvSharp.Cv2.ImDecode(
            Fixtures.All.First(p => p.Genuine).A,
            OpenCvSharp.ImreadModes.Unchanged);
        using var blurred = new OpenCvSharp.Mat();
        OpenCvSharp.Cv2.GaussianBlur(
            source, blurred, new OpenCvSharp.Size(31, 31), 9);
        OpenCvSharp.Cv2.ImEncode(".png", blurred, out byte[] degraded);
        byte[] healthy = Fixtures.All.First(p => p.Genuine).B;

        using HttpResponseMessage response = await _client.PostAsJsonAsync(
            "/api/compare",
            new { imageA = B64(degraded), imageB = B64(healthy) });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        using JsonDocument doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal("rescan_required", doc.RootElement.GetProperty("status").GetString());
        Assert.False(
            string.IsNullOrWhiteSpace(doc.RootElement.GetProperty("rescanReason").GetString()));

        // Scan advice present, handwriting advice withheld.
        JsonElement scan = doc.RootElement.GetProperty("feedback").GetProperty("scan");
        Assert.True(scan.GetArrayLength() > 0);
        Assert.Equal(
            0,
            doc.RootElement.GetProperty("feedback").GetProperty("handwriting")
                .GetArrayLength());
    }

    [Fact]
    public async Task Same_request_twice_returns_the_same_similarity()
    {
        FixturePair pair = Fixtures.All.First(p => !p.Genuine);
        using JsonDocument first = await CompareAsync(pair.A, pair.B);
        using JsonDocument second = await CompareAsync(pair.A, pair.B);

        Assert.Equal(
            first.RootElement.GetProperty("similarity").GetDouble(),
            second.RootElement.GetProperty("similarity").GetDouble());
        Assert.Equal(
            first.RootElement.GetProperty("verdict").GetString(),
            second.RootElement.GetProperty("verdict").GetString());
    }
}
