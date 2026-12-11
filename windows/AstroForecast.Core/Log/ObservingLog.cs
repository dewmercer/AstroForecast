using System.Text.Json;
using System.Text.Json.Serialization;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Log;

// Port of Log/ObservingLog.swift: the same JSON (camelCase, dates in seconds since 1970), so entries can move
// between the platforms later. Windows keeps its log on the PC only.

/// One observing session: when and where, the night's forecast, how the sky really was, and notes.
public sealed record LogEntry(
    [property: JsonPropertyName("id")] Guid Id,
    /// When the session took place, Unix seconds.
    [property: JsonPropertyName("date")] double Date,
    [property: JsonPropertyName("placeName")] string PlaceName,
    [property: JsonPropertyName("modified")] double Modified,
    [property: JsonPropertyName("placeID")] Guid? PlaceId = null,
    [property: JsonPropertyName("forecastPlanetary")] Rating? ForecastPlanetary = null,
    [property: JsonPropertyName("forecastDeepSky")] Rating? ForecastDeepSky = null,
    [property: JsonPropertyName("seeing")] Rating? Seeing = null,
    [property: JsonPropertyName("transparency")] Rating? Transparency = null,
    [property: JsonPropertyName("targets")] string Targets = "",
    [property: JsonPropertyName("notes")] string Notes = "");

public static class ObservingLog
{
    private static readonly JsonSerializerOptions Options = new()
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    public static string Encode(IEnumerable<LogEntry> entries) => JsonSerializer.Serialize(entries.ToList(), Options);

    /// Null when the text isn't a log.
    public static IReadOnlyList<LogEntry>? Decode(string json)
    {
        try
        {
            return JsonSerializer.Deserialize<List<LogEntry>>(json, Options)?
                .Select(e => e with { Targets = e.Targets ?? "", Notes = e.Notes ?? "" }).ToList();
        }
        catch (JsonException)
        {
            return null;
        }
    }

    /// Every entry from both lists once: of two copies the later edit wins (on a tie, the first list's). Newest first.
    public static IReadOnlyList<LogEntry> Merged(IEnumerable<LogEntry> first, IEnumerable<LogEntry> second)
    {
        var byId = new Dictionary<Guid, LogEntry>();
        foreach (var entry in first.Concat(second))
            if (!byId.TryGetValue(entry.Id, out var existing) || entry.Modified > existing.Modified) byId[entry.Id] = entry;
        return Sorted(byId.Values);
    }

    /// Newest observation first; entries at the same time by id, so the order is stable.
    public static IReadOnlyList<LogEntry> Sorted(IEnumerable<LogEntry> entries) =>
        entries.OrderByDescending(e => e.Date).ThenBy(e => e.Id.ToString("D").ToUpperInvariant(), StringComparer.Ordinal).ToList();
}
