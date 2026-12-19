using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace SignaCheck.Tests;

/// SCRATCH: which WebApplicationFactory configuration-injection mechanism
/// actually reaches WebApplicationBuilder.Configuration in Program.cs?
public class ConfigInjectionProbeTests
{
    [Fact]
    public void Probe()
    {
        var results = new List<string>();

        // (a) UseSetting (host settings)
        using (var f1 = new WebApplicationFactory<Program>().WithWebHostBuilder(
                   b => b.UseSetting("SIGNACHECK_PROBE_KEY", "from-usetting")))
        {
            IConfiguration c = f1.Services.GetRequiredService<IConfiguration>();
            results.Add($"UseSetting: '{c["SIGNACHECK_PROBE_KEY"]}'");
        }

        // (b) ConfigureAppConfiguration (app settings)
        using (var f2 = new WebApplicationFactory<Program>().WithWebHostBuilder(
                   b => b.ConfigureAppConfiguration((_, cfg) =>
                       cfg.AddInMemoryCollection(
                           new Dictionary<string, string?> { ["SIGNACHECK_PROBE_KEY"] = "from-inmemory" }))))
        {
            IConfiguration c = f2.Services.GetRequiredService<IConfiguration>();
            results.Add($"ConfigureAppConfiguration: '{c["SIGNACHECK_PROBE_KEY"]}'");
        }

        // (c) env var, for reference
        Environment.SetEnvironmentVariable("SIGNACHECK_PROBE_KEY", "from-env");
        using (var f3 = new WebApplicationFactory<Program>())
        {
            IConfiguration c = f3.Services.GetRequiredService<IConfiguration>();
            results.Add($"env: '{c["SIGNACHECK_PROBE_KEY"]}'");
        }
        Environment.SetEnvironmentVariable("SIGNACHECK_PROBE_KEY", null);

        throw new Xunit.Sdk.XunitException(string.Join(" | ", results));
    }
}
