// windows/AstroForecast.Core.Tests/ParityFixture.cs
//
// Purpose:
//   The Swift parity exporter's output types, and loading them for the parity tests.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Text.Json;
using System.Text.Json.Serialization;

namespace AstroForecast.Core.Tests;

/// <summary>
/// The Swift exporter's output for one case (windows/Parity/expected/&lt;id&gt;.json); see windows/Parity/README.md.
/// </summary>
/// <param name="Id">The case's id.</param>
/// <param name="Now">The moment the Swift engine ran at, Unix seconds.</param>
/// <param name="Nights">The nights it built.</param>
/// <param name="Tonight">Tonight's summary, or null.</param>
/// <param name="Decisions">The alert decisions for each score and threshold.</param>
public sealed record ParityFixture(
    [property: JsonPropertyName("id")] string Id,
    [property: JsonPropertyName("now")] double Now,
    [property: JsonPropertyName("nights")] IReadOnlyList<ParityNight> Nights,
    [property: JsonPropertyName("tonight")] ParityTonight? Tonight,
    [property: JsonPropertyName("decisions")] IReadOnlyList<ParityDecisionCase> Decisions)
{
    /// <summary>The Parity folder copied beside the tests.</summary>
    public static string Directory => Path.Combine(AppContext.BaseDirectory, "Parity");

    /// <summary>Reads a case's expected output.</summary>
    /// <param name="id">The case's id.</param>
    /// <returns>The fixture.</returns>
    public static ParityFixture Load(string id) =>
        JsonSerializer.Deserialize<ParityFixture>(File.ReadAllText(Path.Combine(Directory, "expected", id + ".json")))!;

    /// <summary>Reads the parity cases from cases.json.</summary>
    /// <returns>The cases.</returns>
    public static IReadOnlyList<ParityCase> Cases() =>
        JsonSerializer.Deserialize<ParityCases>(File.ReadAllText(Path.Combine(Directory, "cases.json")))!.Cases;
}

/// <summary>The parity cases file.</summary>
/// <param name="Cases">The cases.</param>
public sealed record ParityCases([property: JsonPropertyName("cases")] IReadOnlyList<ParityCase> Cases);

/// <summary>One parity case: a place, a moment and the scoring options.</summary>
/// <param name="Id">The case's id.</param>
/// <param name="Inputs">Another case whose inputs it reuses, or null.</param>
/// <param name="Name">The place's name.</param>
/// <param name="Latitude">The latitude, degrees.</param>
/// <param name="Longitude">The longitude, degrees.</param>
/// <param name="PlaceId">The place's id.</param>
/// <param name="IgnoreMoon">Rate deep sky by the Sun alone.</param>
/// <param name="Bortle">The place's Bortle class, or null.</param>
/// <param name="Now">The moment to build at, or null for the input's own.</param>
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
    /// <summary>The id the input files are named after.</summary>
    public string InputId => Inputs ?? Id;
    /// <inheritdoc/>
    public override string ToString() => Id;
}

/// <summary>A night as the Swift engine built it.</summary>
/// <param name="EveningDate">The evening's year, month and day.</param>
/// <param name="Start">The night's start, Unix seconds.</param>
/// <param name="End">Its end, Unix seconds.</param>
/// <param name="TimeZone">The IANA time zone id.</param>
/// <param name="Darkness">How dark it gets.</param>
/// <param name="DarkInterval">When it is dark as [start, end], or null.</param>
/// <param name="DarkHours">The top-of-hour instants with the Sun below the horizon.</param>
/// <param name="Planetary">The planetary score.</param>
/// <param name="DeepSky">The deep-sky score.</param>
/// <param name="Confidence">Confidence in the cloud forecast.</param>
/// <param name="SeeingConfidence">Confidence in the seeing.</param>
/// <param name="MoonIlluminationAtMidnight">The Moon's illumination at midnight, 0...1.</param>
/// <param name="Moon">The Moon over the night.</param>
/// <param name="Hours">The scored dark hours.</param>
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

/// <summary>A night score as the Swift engine computed it.</summary>
/// <param name="Rating">The rating, 1–5.</param>
/// <param name="Window">Its window as [start, end], or null.</param>
/// <param name="Factor">What limits it.</param>
public sealed record ParityNightScore(
    [property: JsonPropertyName("rating")] int Rating,
    [property: JsonPropertyName("window")] double[]? Window,
    [property: JsonPropertyName("factor")] string Factor);

/// <summary>The Moon over a night.</summary>
/// <param name="IsUpAtStart">Whether the Moon is up at the window's start.</param>
/// <param name="Events">The rises and sets, in order.</param>
/// <param name="Illumination">The mean illuminated fraction while up, or null.</param>
public sealed record ParityMoon(
    [property: JsonPropertyName("isUpAtStart")] bool IsUpAtStart,
    [property: JsonPropertyName("events")] IReadOnlyList<ParityMoonEvent> Events,
    [property: JsonPropertyName("illumination")] double? Illumination);

/// <summary>A moonrise or moonset.</summary>
/// <param name="Kind">"rise" or "set".</param>
/// <param name="Time">When, Unix seconds.</param>
public sealed record ParityMoonEvent(
    [property: JsonPropertyName("kind")] string Kind,
    [property: JsonPropertyName("time")] double Time);

/// <summary>An hour as the Swift engine scored it.</summary>
/// <param name="Time">The hour's start, Unix seconds.</param>
/// <param name="Seeing">Its seeing.</param>
/// <param name="Transparency">Its transparency.</param>
/// <param name="DewRisk">Whether dew is likely.</param>
/// <param name="SunAltitude">The Sun's altitude in degrees.</param>
/// <param name="MoonAltitude">The Moon's altitude, degrees.</param>
/// <param name="MoonIllumination">The Moon's illuminated fraction, 0...1.</param>
/// <param name="Planetary">The planetary score.</param>
/// <param name="DeepSky">The deep-sky score.</param>
/// <param name="AerosolOpticalDepth">The AOD, or null when unknown.</param>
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

/// <summary>A seeing estimate as the Swift engine made it.</summary>
/// <param name="Rating">The rating, 1–5.</param>
/// <param name="ArcsecondsMin">The best seeing, arcseconds.</param>
/// <param name="ArcsecondsMax">The worst seeing, arcseconds.</param>
/// <param name="JetStreamSpeed">The strongest upper-level wind in m/s, or null without upper-air data.</param>
/// <param name="MaxShear">The largest weighted shear in m/s per km, or null.</param>
/// <param name="LargestPenalty">The term costing the most, or null when none costs anything.</param>
/// <param name="WindGusts">The 10 m gusts in m/s, or null.</param>
public sealed record ParitySeeing(
    [property: JsonPropertyName("rating")] int Rating,
    [property: JsonPropertyName("arcsecondsMin")] double ArcsecondsMin,
    [property: JsonPropertyName("arcsecondsMax")] double ArcsecondsMax,
    [property: JsonPropertyName("jetStreamSpeed")] double? JetStreamSpeed,
    [property: JsonPropertyName("maxShear")] double? MaxShear,
    [property: JsonPropertyName("largestPenalty")] string? LargestPenalty,
    [property: JsonPropertyName("windGusts")] double? WindGusts);

/// <summary>An hour's score as the Swift engine computed it.</summary>
/// <param name="Rating">The rating, 1–5.</param>
/// <param name="Factor">What limits it.</param>
public sealed record ParityScore(
    [property: JsonPropertyName("rating")] int Rating,
    [property: JsonPropertyName("factor")] string Factor);

/// <summary>Tonight's summary as the Swift engine made it.</summary>
/// <param name="NightStart">Tonight's start.</param>
/// <param name="NextNightStarts">The starts of the nights after it.</param>
/// <param name="TimeZone">The IANA time zone id.</param>
public sealed record ParityTonight(
    [property: JsonPropertyName("nightStart")] double NightStart,
    [property: JsonPropertyName("nextNightStarts")] double[] NextNightStarts,
    [property: JsonPropertyName("timeZone")] string TimeZone);

/// <summary>An alert decision for one rule.</summary>
/// <param name="ScoreKind">The score watched.</param>
/// <param name="Threshold">The lowest rating worth an alert.</param>
/// <param name="Decision">The decision, or null for no alert.</param>
public sealed record ParityDecisionCase(
    [property: JsonPropertyName("scoreKind")] string ScoreKind,
    [property: JsonPropertyName("threshold")] int Threshold,
    [property: JsonPropertyName("decision")] ParityDecision? Decision);

/// <summary>An alert as the Swift engine decided it.</summary>
/// <param name="Kind">The score it is for.</param>
/// <param name="Rating">The rating, 1–5.</param>
/// <param name="Window">Its window as [start, end].</param>
/// <param name="NightKey">The once-only key.</param>
public sealed record ParityDecision(
    [property: JsonPropertyName("kind")] string Kind,
    [property: JsonPropertyName("rating")] int Rating,
    [property: JsonPropertyName("window")] double[] Window,
    [property: JsonPropertyName("nightKey")] string NightKey);
