// windows/AstroForecast.Core/Log/ObservingLog.cs
//
// Purpose:
//   The observing log's entries and their JSON encoding, shared with the Apple apps.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Text.Json;
using System.Text.Json.Serialization;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Log;

// Port of Log/ObservingLog.swift: the same JSON (camelCase, dates in seconds since 1970), so entries can move
// between the platforms later. Windows keeps its log on the PC only.

/// <summary>One observing session: when and where, the night's forecast, how the sky really was, and notes.</summary>
/// <param name="Id">The entry's id, stable across devices.</param>
/// <param name="Date">When the session took place.</param>
/// <param name="PlaceName">The place's name when the entry was made.</param>
/// <param name="Modified">The last edit; the later edit wins when copies of an entry meet.</param>
/// <param name="PlaceId">The place's id, or null when it wasn't a saved place.</param>
/// <param name="ForecastPlanetary">
/// The forecast for that night when the entry was made, to compare with what was seen.
/// </param>
/// <param name="ForecastDeepSky">The deep-sky forecast for that night, or null.</param>
/// <param name="Seeing">The observer's own ratings of the night.</param>
/// <param name="Transparency">The observer's transparency rating, or null.</param>
/// <param name="Targets">What was observed.</param>
/// <param name="Notes">Free-form notes.</param>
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

/// <summary>
/// The log's storage format and merge rule, shared by local files and iCloud sync. Each entry syncs under its own key
/// ("log.&lt;id&gt;"), as JSON with dates in seconds since 1970; a deleted entry's key holds its tombstone.
/// </summary>
public static class ObservingLog
{
    /// <summary>Leaves null fields out of the JSON.</summary>
    private static readonly JsonSerializerOptions Options = new()
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    /// <summary>Encodes entries as a JSON array.</summary>
    /// <param name="entries">The entries.</param>
    /// <returns>Their JSON array.</returns>
    public static string Encode(IEnumerable<LogEntry> entries) => JsonSerializer.Serialize(entries.ToList(), Options);

    /// <summary>Null when the text isn't a log.</summary>
    /// <param name="json">The JSON text.</param>
    /// <returns>The entries, or null if the text isn't a log.</returns>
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

    /// <summary>
    /// Every entry from both lists once: of two copies the later edit wins (on a tie, the first list's). Newest first.
    /// </summary>
    /// <param name="first">One list.</param>
    /// <param name="second">The other.</param>
    /// <returns>The merged entries.</returns>
    public static IReadOnlyList<LogEntry> Merged(IEnumerable<LogEntry> first, IEnumerable<LogEntry> second)
    {
        var byId = new Dictionary<Guid, LogEntry>();
        foreach (var entry in first.Concat(second))
            if (!byId.TryGetValue(entry.Id, out var existing) || entry.Modified > existing.Modified) byId[entry.Id] = entry;
        return Sorted(byId.Values);
    }

    /// <summary>Newest observation first; entries at the same time by id, so the order is stable.</summary>
    /// <param name="entries">The entries.</param>
    /// <returns>Them sorted.</returns>
    public static IReadOnlyList<LogEntry> Sorted(IEnumerable<LogEntry> entries) =>
        entries.OrderByDescending(e => e.Date).ThenBy(e => e.Id.ToString("D").ToUpperInvariant(), StringComparer.Ordinal).ToList();
}
