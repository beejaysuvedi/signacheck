using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;

namespace SignaCheck.Tests;

/// Step 6 — production hardening: HTTP Basic auth, per-IP rate limiting
/// and upload size caps on the HTTP surface.
///
/// Settings are injected per-factory through configuration (never process
/// environment variables) so these tests cannot leak into the other test
/// classes that share the process.
public class SecurityTests
{
    private static WebApplicationFactory<Program> FactoryWith(
        params (string Key, string Value)[] settings)
    {
        return new WebApplicationFactory<Program>().WithWebHostBuilder(builder =>
        {
            builder.ConfigureAppConfiguration((_, config) =>
            {
                config.AddInMemoryCollection(
                    settings.ToDictionary(s => s.Key, s => (string?)s.Value));
            });
        });
    }

    private static string B64(byte[] bytes) => Convert.ToBase64String(bytes);

    private static object Payload(FixturePair pair) =>
        new { imageA = B64(pair.A), imageB = B64(pair.B) };

    // --- Basic auth -------------------------------------------------------

    [Fact]
    public async Task Compare_without_credentials_is_rejected_when_auth_is_configured()
    {
        using WebApplicationFactory<Program> factory = FactoryWith(
            ("SIGNACHECK_API_USER", "signacheck"),
            ("SIGNACHECK_API_PASS", "correct horse battery staple"));
        using HttpClient client = factory.CreateClient();

        FixturePair pair = Fixtures.All.First(p => p.Genuine);
        using HttpResponseMessage response = await client.PostAsJsonAsync(
            "/api/compare", Payload(pair));

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
        Assert.True(
            response.Headers.Contains("WWW-Authenticate"),
            "401 must carry a WWW-Authenticate challenge");

        using JsonDocument doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal("unauthorized", doc.RootElement.GetProperty("code").GetString());
    }

    [Fact]
    public async Task Compare_with_wrong_password_is_rejected()
    {
        using WebApplicationFactory<Program> factory = FactoryWith(
            ("SIGNACHECK_API_USER", "signacheck"),
            ("SIGNACHECK_API_PASS", "correct horse battery staple"));
        using HttpClient client = factory.CreateClient();
        client.DefaultRequestHeaders.Authorization =
            new("Basic", Convert.ToBase64String(
                Encoding.UTF8.GetBytes("signacheck:wrong password")));

        FixturePair pair = Fixtures.All.First(p => p.Genuine);
        using HttpResponseMessage response = await client.PostAsJsonAsync(
            "/api/compare", Payload(pair));

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task Compare_with_correct_credentials_succeeds()
    {
        using WebApplicationFactory<Program> factory = FactoryWith(
            ("SIGNACHECK_API_USER", "signacheck"),
            ("SIGNACHECK_API_PASS", "correct horse battery staple"));
        using HttpClient client = factory.CreateClient();
        client.DefaultRequestHeaders.Authorization =
            new("Basic", Convert.ToBase64String(
                Encoding.UTF8.GetBytes("signacheck:correct horse battery staple")));

        FixturePair pair = Fixtures.All.First(p => p.Genuine);
        using HttpResponseMessage response = await client.PostAsJsonAsync(
            "/api/compare", Payload(pair));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        using JsonDocument doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal("ok", doc.RootElement.GetProperty("status").GetString());
    }

    [Fact]
    public async Task Health_stays_open_without_credentials()
    {
        using WebApplicationFactory<Program> factory = FactoryWith(
            ("SIGNACHECK_API_USER", "signacheck"),
            ("SIGNACHECK_API_PASS", "correct horse battery staple"));
        using HttpClient client = factory.CreateClient();

        using HttpResponseMessage response = await client.GetAsync("/api/health");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    // --- Rate limiting ----------------------------------------------------

    [Fact]
    public async Task Compare_over_the_rate_limit_returns_429_with_retry_after()
    {
        using WebApplicationFactory<Program> factory =
            FactoryWith(("SIGNACHECK_RATE_LIMIT", "2"));
        using HttpClient client = factory.CreateClient();
        FixturePair pair = Fixtures.All.First(p => !p.Genuine);

        for (int i = 0; i < 2; i++)
        {
            using HttpResponseMessage allowed = await client.PostAsJsonAsync(
                "/api/compare", Payload(pair));
            Assert.Equal(HttpStatusCode.OK, allowed.StatusCode);
        }

        using HttpResponseMessage limited = await client.PostAsJsonAsync(
            "/api/compare", Payload(pair));
        Assert.Equal(HttpStatusCode.TooManyRequests, limited.StatusCode);
        Assert.True(
            limited.Headers.Contains("Retry-After"),
            "429 must tell the client when to retry");

        using JsonDocument doc = JsonDocument.Parse(await limited.Content.ReadAsStringAsync());
        Assert.Equal("rate_limited", doc.RootElement.GetProperty("code").GetString());
    }

    [Fact]
    public async Task Health_is_not_rate_limited_by_the_compare_budget()
    {
        using WebApplicationFactory<Program> factory =
            FactoryWith(("SIGNACHECK_RATE_LIMIT", "1"));
        using HttpClient client = factory.CreateClient();

        for (int i = 0; i < 5; i++)
        {
            using HttpResponseMessage response = await client.GetAsync("/api/health");
            Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        }
    }

    // --- Upload size caps -------------------------------------------------

    [Fact]
    public async Task Oversized_image_payload_returns_413()
    {
        using WebApplicationFactory<Program> factory = new WebApplicationFactory<Program>();
        using HttpClient client = factory.CreateClient();

        // Base64 of 8 MB raw bytes is ~11.19 M characters; go past it so
        // the encoded-length guard fires before any decode allocation.
        string oversized = new('A', 11_500_000);
        using HttpResponseMessage response = await client.PostAsJsonAsync(
            "/api/compare", new { imageA = oversized, imageB = "AAAA" });

        Assert.Equal(HttpStatusCode.RequestEntityTooLarge, response.StatusCode);
        using JsonDocument doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal("oversized", doc.RootElement.GetProperty("code").GetString());
    }
}
