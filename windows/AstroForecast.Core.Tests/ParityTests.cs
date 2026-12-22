// windows/AstroForecast.Core.Tests/ParityTests.cs
//
// Purpose:
//   Checks that the C# engine scores the recorded inputs exactly as the Swift Kit does.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;
using AstroForecast.Core.Notifications;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.Core.Seeing;

namespace AstroForecast.Core.Tests;

/// <summary>
/// The whole engine against the Swift Kit's recorded output (windows/Parity/expected) for every case in cases.json:
/// ratings, windows, factors and decisions exactly; intermediate values within 1e-6.
/// </summary>
public class ParityTests
{
    /// <summary>How close C# and Swift numbers must be.</summary>
    private const double Tolerance = 1e-6;

    /// <summary>The parity cases exported from the Swift Kit.</summary>
    /// <returns>The cases.</returns>
    public static TheoryData<ParityCase> Cases()
    {
        var data = new TheoryData<ParityCase>();
        foreach (var c in ParityFixture.Cases()) data.Add(c);
        return data;
    }

    /// <summary>A recorded Open-Meteo response from Parity/inputs.</summary>
    /// <param name="name">The file's name without .json.</param>
    /// <returns>Its bytes, or null when there is no such file.</returns>
    private static byte[]? Input(string name)
    {
        var path = Path.Combine(ParityFixture.Directory, "inputs", name + ".json");
        return File.Exists(path) ? File.ReadAllBytes(path) : null;
    }

    /// <summary>Test: Engine matches swift.</summary>
    /// <param name="c">The parity case.</param>
    [Theory, MemberData(nameof(Cases))]
    public void EngineMatchesSwift(ParityCase c)
    {
        var expected = ParityFixture.Load(c.Id);
        var weather = OpenMeteoDecoder.Forecast(Input(c.InputId + "-forecast")!);
        var air = Input(c.InputId + "-air");
        var aerosol = air is null ? new Dictionary<double, double>() : AirQualityDecoder.AerosolOpticalDepth(air);
        var place = new Place(c.PlaceId, c.Name, Coordinate.Create(c.Latitude, c.Longitude)!.Value);
        var now = expected.Now;
        var nights = ForecastBuilder.Build(new ForecastBundle(weather, aerosol, now), place.Coordinate, now,
            options: new ScoringOptions(c.IgnoreMoon, c.Bortle));

        var mismatches = new List<string>();
        /// <summary>Records a mismatch unless the values are equal.</summary>
        /// <param name="where">The night or hour compared.</param>
        /// <param name="field">The field compared.</param>
        /// <param name="swift">The Swift engine's value.</param>
        /// <param name="csharp">The C# engine's value.</param>
        void Check(string where, string field, object? swift, object? csharp)
        {
            if (!Equals(swift, csharp)) mismatches.Add($"{c.Id} {where} {field}: Swift {Show(swift)}, C# {Show(csharp)}");
        }
        /// <summary>Records a mismatch unless the values agree within the tolerance or are both null.</summary>
        /// <param name="where">The night or hour compared.</param>
        /// <param name="field">The field compared.</param>
        /// <param name="swift">The Swift engine's value.</param>
        /// <param name="csharp">The C# engine's value.</param>
        void Near(string where, string field, double? swift, double? csharp)
        {
            var same = swift is null ? csharp is null : csharp is not null && Math.Abs(swift.Value - csharp.Value) <= Tolerance;
            if (!same) mismatches.Add($"{c.Id} {where} {field}: Swift {Show(swift)}, C# {Show(csharp)}");
        }

        Check("", "night count", expected.Nights.Count, nights.Count);
        for (var i = 0; i < Math.Min(expected.Nights.Count, nights.Count); i++)
        {
            var (s, n) = (expected.Nights[i], nights[i]);
            var where = $"night {s.EveningDate}";
            Check(where, "eveningDate", s.EveningDate, n.Window.EveningDate.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture));
            Check(where, "start", s.Start, n.Window.Start);
            Check(where, "planetary", Show(s.Planetary), Show(n.Planetary));
            Check(where, "deepSky", Show(s.DeepSky), Show(n.DeepSky));
            Check(where, "confidence", s.Confidence, n.Confidence.ToString().ToLowerInvariant());
            Check(where, "seeingConfidence", s.SeeingConfidence, n.SeeingConfidence.ToString().ToLowerInvariant());
            Near(where, "moonIlluminationAtMidnight", s.MoonIlluminationAtMidnight, n.MoonIlluminationAtMidnight);
            Check(where, "hour count", s.Hours.Count, n.Hours.Count);
            for (var j = 0; j < Math.Min(s.Hours.Count, n.Hours.Count); j++)
            {
                var (sh, nh) = (s.Hours[j], n.Hours[j]);
                var at = $"{where} hour {sh.Time}";
                Check(at, "time", sh.Time, nh.Time);
                Check(at, "seeing.rating", sh.Seeing.Rating, (int)nh.Seeing.Rating);
                Check(at, "seeing.arcseconds", (sh.Seeing.ArcsecondsMin, sh.Seeing.ArcsecondsMax), (nh.Seeing.ArcsecondsMin, nh.Seeing.ArcsecondsMax));
                Near(at, "seeing.jetStreamSpeed", sh.Seeing.JetStreamSpeed, nh.Seeing.JetStreamSpeed);
                Near(at, "seeing.maxShear", sh.Seeing.MaxShear, nh.Seeing.MaxShear);
                Check(at, "seeing.largestPenalty", sh.Seeing.LargestPenalty, Term(nh.Seeing.LargestPenalty));
                Near(at, "seeing.windGusts", sh.Seeing.WindGusts, nh.Seeing.WindGusts);
                Check(at, "transparency", sh.Transparency, (int)nh.Transparency);
                Check(at, "dewRisk", sh.DewRisk, nh.DewRisk);
                Near(at, "sunAltitude", sh.SunAltitude, nh.SunAltitude);
                Near(at, "moonAltitude", sh.MoonAltitude, nh.MoonAltitude);
                Near(at, "moonIllumination", sh.MoonIllumination, nh.MoonIllumination);
                Check(at, "planetary", $"{sh.Planetary.Rating} {sh.Planetary.Factor}", $"{(int)nh.Planetary.Rating} {nh.Planetary.LimitingFactor.ParityString}");
                Check(at, "deepSky", $"{sh.DeepSky.Rating} {sh.DeepSky.Factor}", $"{(int)nh.DeepSky.Rating} {nh.DeepSky.LimitingFactor.ParityString}");
                Near(at, "aerosolOpticalDepth", sh.AerosolOpticalDepth, nh.AerosolOpticalDepth);
            }
        }

        var summary = TonightSummary.Make(place, nights, now, false, now);
        Check("tonight", "present", expected.Tonight is not null, summary is not null);
        if (expected.Tonight is { } t && summary is not null)
        {
            Check("tonight", "nightStart", t.NightStart, summary.Night.Window.Start);
            Check("tonight", "nextNightStarts", string.Join(",", t.NextNightStarts), string.Join(",", summary.NextNights.Select(x => x.Window.Start)));
            Check("tonight", "timeZone", t.TimeZone, summary.TimeZone.Id);
            foreach (var d in expected.Decisions)
            {
                var kind = Enum.Parse<ScoreKind>(d.ScoreKind, ignoreCase: true);
                var rule = new NotificationRule(true, place.Id, kind, (Rating)d.Threshold);
                var decision = NotificationDecider.Decide(summary.Night, place.Id, rule, new HashSet<string>());
                var swift = d.Decision is { } x ? $"{x.Kind} {x.Rating} {x.Window[0]}-{x.Window[1]} {x.NightKey}" : "none";
                var csharp = decision is { } y
                    ? $"{Camel(y.Kind)} {(int)y.Rating} {y.Window.Start}-{y.Window.End} {y.NightKey}" : "none";
                Check($"decision {d.ScoreKind}≥{d.Threshold}", "decision", swift, csharp);
            }
        }

        Assert.True(mismatches.Count == 0, string.Join("\n", mismatches.Take(20)));
    }

    /// <summary>A score kind as the Swift exporter writes it.</summary>
    /// <param name="kind">The kind.</param>
    /// <returns>"planetary", "deepSky" or "either".</returns>
    private static string Camel(ScoreKind kind) => kind switch
    {
        ScoreKind.Planetary => "planetary",
        ScoreKind.DeepSky => "deepSky",
        _ => "either",
    };

    /// <summary>A seeing term as the Swift exporter writes it.</summary>
    /// <param name="term">The term, or null.</param>
    /// <returns>Its camel-case name, or null.</returns>
    private static string? Term(SeeingTerm? term) => term switch
    {
        null => null,
        SeeingTerm.JetStream => "jetStream",
        _ => term.ToString()!.ToLowerInvariant(),
    };

    /// <summary>A fixture's night score as text, for failure messages.</summary>
    /// <param name="s">The score.</param>
    /// <returns>"rating start-end factor".</returns>
    private static string Show(ParityNightScore s) =>
        $"{s.Rating} {(s.Window is null ? "-" : $"{s.Window[0]}-{s.Window[1]}")} {s.Factor}";

    /// <summary>A C# night score as text, for failure messages.</summary>
    /// <param name="s">The score.</param>
    /// <returns>"rating start-end factor".</returns>
    private static string Show(NightScore s) =>
        $"{(int)s.Rating} {(s.Window is { } w ? $"{w.Start}-{w.End}" : "-")} {s.LimitingFactor.ParityString}";

    /// <summary>A value as text, for failure messages; doubles round-trip.</summary>
    /// <param name="value">The value, or null.</param>
    /// <returns>The text.</returns>
    private static string Show(object? value) => value switch
    {
        null => "null",
        double d => d.ToString("R", CultureInfo.InvariantCulture),
        _ => value.ToString() ?? "null",
    };
}
