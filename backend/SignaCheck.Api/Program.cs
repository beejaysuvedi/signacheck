using OpenCvSharp;
using SignaCheck.Api.Imaging;

var builder = WebApplication.CreateBuilder(args);
var app = builder.Build();

app.MapGet("/api/health", () => Results.Ok(new
{
    status = "ok",
    opencv = Cv2.GetVersionString(),
}));

app.Run();

/// Exposed for WebApplicationFactory-based integration tests.
public partial class Program;
