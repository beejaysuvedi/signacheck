using System.Text.Json;

namespace SignaCheck.Tests;

/// The labelled test set exported from the Flutter side
/// (`flutter test test/phase6_export_fixtures_test.dart`) — the exact same
/// images the BEFORE score table was produced from.
public sealed record FixturePair(string Id, bool Genuine, string Description, byte[] A, byte[] B);

public static class Fixtures
{
    private static readonly Lazy<IReadOnlyList<FixturePair>> LazyLoad = new(Load);

    public static IReadOnlyList<FixturePair> All => LazyLoad.Value;

    public static string DirectoryPath =>
        Path.Combine(AppContext.BaseDirectory, "Fixtures");

    private static IReadOnlyList<FixturePair> Load()
    {
        string manifestPath = Path.Combine(DirectoryPath, "manifest.json");
        using var stream = File.OpenRead(manifestPath);
        using var doc = JsonDocument.Parse(stream);

        var pairs = new List<FixturePair>();
        foreach (JsonElement entry in doc.RootElement.EnumerateArray())
        {
            string id = entry.GetProperty("id").GetString()!;
            bool genuine = entry.GetProperty("genuine").GetBoolean();
            string description = entry.GetProperty("description").GetString()!;
            byte[] a = File.ReadAllBytes(Path.Combine(DirectoryPath, entry.GetProperty("a").GetString()!));
            byte[] b = File.ReadAllBytes(Path.Combine(DirectoryPath, entry.GetProperty("b").GetString()!));
            pairs.Add(new FixturePair(id, genuine, description, a, b));
        }

        return pairs;
    }

    public static FixturePair Single(string id) =>
        All.FirstOrDefault(p => p.Id == id)
        ?? throw new InvalidOperationException($"fixture {id} not found");
}
