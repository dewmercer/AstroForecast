using System.Text.Json;
using System.Text.Json.Serialization;

namespace AstroForecast.Core.Tests;

/// The Swift exporter's output for one case (windows/Parity/expected/<id>.json); see windows/Parity/README.md.
public sealed record ParityFixture(
    [property: JsonPropertyName("id")] string Id,
    [property: JsonPropertyName("now")] double Now,
    [property: JsonPropertyName("nights")] IReadOnlyList<ParityNight> Nights,
    [property: JsonPropertyName("tonight")] ParityTonight? Tonight,
    [property: JsonPropertyName("decisions")] IReadOnlyList<ParityDecisionCase> Decisions)
{
    public static string Directory => Path.Combine(AppContext.BaseDirectory, "Parity");

    public static ParityFixture Load(string id) =>
        JsonSerializer.Deserialize<ParityFixture>(File.ReadAllText(Path.Combine(Directory, "expected", id + ".json")))!;

    public static IReadOnlyList<ParityCase> Cases() =>
        JsonSerializer.Deserialize<ParityCases>(File.ReadAllText(Path.Combine(Directory, "cases.json")))!.Cases;
}

public sealed record ParityCases([property: JsonPropertyName("cases")] IReadOnlyList<ParityCase> Cases);

public sealed record ParityCase(
    [property: JsonPropertyName("id")] string Id,
    [property: JsonPropertyName("inputs")] string? Inputs,
    [property: JsonPropertyName("name")] string Name,
    [property: JsonPropertyName("latitude")] double Latitude,
    [property: JsonPropertyName("longitude")] double Longitude,
    [property: JsonPropertyName("placeID")] Guid PlaceId,
    [property: JsonPropertyName("ignoreMoon")] bool IgnoreMoon,
    [property: JsonPropertyName("bortle")] int? Bortle,
    [property: JsonPropertyName("now")] double? Now)
{
    public string InputId => Inputs ?? Id;
    public override string ToString() => Id;
}

public sealed record ParityNight(
    [property: JsonPropertyName("eveningDate")] string EveningDate,
    [property: JsonPropertyName("start")] double Start,
    [property: JsonPropertyName("end")] double End,
    [property: JsonPropertyName("timeZone")] string TimeZone,
    [property: JsonPropertyName("darkness")] string Darkness,
    [property: JsonPropertyName("darkInterval")] double[]? DarkInterval,
    [property: JsonPropertyName("darkHours")] double[] DarkHours,
    [property: JsonPropertyName("planetary")] ParityNightScore Planetary,
    [property: JsonPropertyName("deepSky")] ParityNightScore DeepSky,
    [property: JsonPropertyName("confidence")] string Confidence,
    [property: JsonPropertyName("seeingConfidence")] string SeeingConfidence,
    [property: JsonPropertyName("moonIlluminationAtMidnight")] double MoonIlluminationAtMidnight,
    [property: JsonPropertyName("moon")] ParityMoon Moon,
    [property: JsonPropertyName("hours")] IReadOnlyList<ParityHour> Hours);

public sealed record ParityNightScore(
    [property: JsonPropertyName("rating")] int Rating,
    [property: JsonPropertyName("window")] double[]? Window,
    [property: JsonPropertyName("factor")] string Factor);

public sealed record ParityMoon(
    [property: JsonPropertyName("isUpAtStart")] bool IsUpAtStart,
    [property: JsonPropertyName("events")] IReadOnlyList<ParityMoonEvent> Events,
    [property: JsonPropertyName("illumination")] double? Illumination);

public sealed record ParityMoonEvent(
    [property: JsonPropertyName("kind")] string Kind,
    [property: JsonPropertyName("time")] double Time);

public sealed record ParityHour(
    [property: JsonPropertyName("time")] double Time,
    [property: JsonPropertyName("seeing")] ParitySeeing Seeing,
    [property: JsonPropertyName("transparency")] int Transparency,
    [property: JsonPropertyName("dewRisk")] bool DewRisk,
    [property: JsonPropertyName("sunAltitude")] double SunAltitude,
    [property: JsonPropertyName("moonAltitude")] double MoonAltitude,
    [property: JsonPropertyName("moonIllumination")] double MoonIllumination,
    [property: JsonPropertyName("planetary")] ParityScore Planetary,
    [property: JsonPropertyName("deepSky")] ParityScore DeepSky,
    [property: JsonPropertyName("aerosolOpticalDepth")] double? AerosolOpticalDepth);

public sealed record ParitySeeing(
    [property: JsonPropertyName("rating")] int Rating,
    [property: JsonPropertyName("arcsecondsMin")] double ArcsecondsMin,
    [property: JsonPropertyName("arcsecondsMax")] double ArcsecondsMax,
    [property: JsonPropertyName("jetStreamSpeed")] double? JetStreamSpeed,
    [property: JsonPropertyName("maxShear")] double? MaxShear,
    [property: JsonPropertyName("largestPenalty")] string? LargestPenalty,
    [property: JsonPropertyName("windGusts")] double? WindGusts);

public sealed record ParityScore(
    [property: JsonPropertyName("rating")] int Rating,
    [property: JsonPropertyName("factor")] string Factor);

public sealed record ParityTonight(
    [property: JsonPropertyName("nightStart")] double NightStart,
    [property: JsonPropertyName("nextNightStarts")] double[] NextNightStarts,
    [property: JsonPropertyName("timeZone")] string TimeZone);

public sealed record ParityDecisionCase(
    [property: JsonPropertyName("scoreKind")] string ScoreKind,
    [property: JsonPropertyName("threshold")] int Threshold,
    [property: JsonPropertyName("decision")] ParityDecision? Decision);

public sealed record ParityDecision(
    [property: JsonPropertyName("kind")] string Kind,
    [property: JsonPropertyName("rating")] int Rating,
    [property: JsonPropertyName("window")] double[] Window,
    [property: JsonPropertyName("nightKey")] string NightKey);
