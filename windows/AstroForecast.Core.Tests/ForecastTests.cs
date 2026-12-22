// windows/AstroForecast.Core.Tests/ForecastTests.cs
//
// Purpose:
//   Tests for building nights from a forecast, tonight's summary and the alert decisions.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;
using AstroForecast.Core.Notifications;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.Core.Seeing;
using AstroForecast.Core.Widget;
using NodaTime;
using static AstroForecast.Core.Tests.TestTime;
using Interval = AstroForecast.Core.Models.Interval;
using L = AstroForecast.Core.Seeing.LimitingFactor;

namespace AstroForecast.Core.Tests;

/// <summary>Builders for hours and nights shared by the forecast tests.</summary>
internal static class Builders
{
    /// <summary>An arbitrary base instant, Unix seconds.</summary>
    public const double T0 = 1_800_000_000;
    /// <summary>Good seeing, 1–2″.</summary>
    private static readonly SeeingEstimate GoodSeeing = new(Rating.Good, 1, 2, null, null);

    /// <summary>A plain hour whose planetary and deep-sky scores are the same.</summary>
    /// <param name="time">The hour's start, Unix seconds.</param>
    /// <param name="rating">Its rating; Good by default.</param>
    /// <param name="factor">What limits it; none by default.</param>
    /// <returns>The hour.</returns>
    public static HourForecast Hour(double time, Rating rating = Rating.Good, L? factor = null)
    {
        var score = new Score(rating, factor ?? L.None);
        return new HourForecast(time, Hours.Plain(time), GoodSeeing, Rating.Good, false, -30, -10, 0, score, score);
    }

    /// <summary>A night lasting a day from <c>start</c>, with one hour 10 h in (or none) and the scores given (Good otherwise).</summary>
    /// <param name="start">The night's start, Unix seconds.</param>
    /// <param name="evening">Its evening date.</param>
    /// <param name="zone">The IANA time zone id.</param>
    /// <param name="withHours">Whether it has its hour; true by default.</param>
    /// <param name="planetary">The planetary score, or null for Good.</param>
    /// <param name="deepSky">The deep-sky score, or null for Good.</param>
    /// <returns>The night.</returns>
    public static NightForecast Night(double start, LocalDate evening, string zone = "UTC", bool withHours = true,
        NightScore? planetary = null, NightScore? deepSky = null)
    {
        var window = new NightWindow(evening, start, start + 86_400, Zone(zone), Darkness.Astronomical, null, []);
        var score = new NightScore(Rating.Good, null, L.None);
        return new NightForecast(window, withHours ? [Hour(start + 36_000)] : [], planetary ?? score, deepSky ?? score,
            Confidence.Normal, Confidence.Normal, 0, new MoonNight(false, [], null));
    }
}

// Ported from ForecastBuilderTests.swift (including IgnoreMoonTests).
/// <summary>Tests for Forecast builder.</summary>
public class ForecastBuilderTests
{
    /// <summary>London.</summary>
    private static readonly Coordinate London = Coordinate.Create(51.51, -0.13)!.Value;
    /// <summary>Tromsø, above the Arctic Circle.</summary>
    private static readonly Coordinate Tromso = Coordinate.Create(69.65, 18.96)!.Value;

    /// <summary>The London forecast fixture and an afternoon 15 hours after its first hour.</summary>
    /// <returns>The bundle and the afternoon.</returns>
    private static (ForecastBundle Bundle, double Now) LondonBundle()
    {
        var weather = OpenMeteoDecoder.Forecast(Fixtures.Read("forecast-london"));
        var aerosol = AirQualityDecoder.AerosolOpticalDepth(Fixtures.Read("air-quality-london"));
        var first = weather.Hours[0].Time;
        return (new ForecastBundle(weather, aerosol, first), first + 15 * 3600);
    }

    /// <summary>Builds the London fixture's nights.</summary>
    /// <param name="now">The current time, or null for the fixture's afternoon.</param>
    /// <param name="options">The scoring options, or null for the defaults.</param>
    /// <returns>The nights.</returns>
    private static IReadOnlyList<NightForecast> BuildLondon(double? now = null, ScoringOptions? options = null)
    {
        var (bundle, afternoon) = LondonBundle();
        return ForecastBuilder.Build(bundle, London, now ?? afternoon, options: options);
    }

    /// <summary>The local date of a moment in a zone.</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="zone">The IANA time zone id.</param>
    /// <returns>The date.</returns>
    private static LocalDate LocalDay(double time, string zone) => NightCalendar.ToInstant(time).InZone(Zone(zone)).Date;

    /// <summary>Test: Builds seven nights of dark hours only.</summary>
    [Fact]
    public void BuildsSevenNightsOfDarkHoursOnly()
    {
        var nights = BuildLondon();
        Assert.Equal(7, nights.Count);
        Assert.Contains(nights, n => n.Hours.Count > 0);
        foreach (var night in nights)
        foreach (var hour in night.Hours)
        {
            Assert.True(hour.SunAltitude < 0);
            Assert.Contains(hour.Time, night.Window.DarkHours);
        }
    }

    /// <summary>Test: Planetary window stops before bright twilight.</summary>
    [Fact]
    public void PlanetaryWindowStopsBeforeBrightTwilight()
    {
        var checkedNights = 0;
        foreach (var night in BuildLondon())
        {
            if (night.Planetary.Window is not { } window || night.Planetary.Rating <= Rating.Bad) continue;
            checkedNights++;
            foreach (var hour in night.Hours.Where(h => h.Time >= window.Start && h.Time < window.End))
                Assert.True(hour.SunAltitude < -3);
        }
        Assert.True(checkedNights > 0);
    }

    /// <summary>Test: Each night has its moon rise and set.</summary>
    [Fact]
    public void EachNightHasItsMoonRiseAndSet()
    {
        var nights = BuildLondon();
        foreach (var night in nights)
            Assert.Equal(Lunar.RiseAndSet(new Interval(night.Window.Start, night.Window.End), London), night.Moon);
        Assert.Contains(nights, n => n.Moon.Events.Count > 0);
    }

    /// <summary>Test: Confidence bands.</summary>
    [Fact]
    public void ConfidenceBands()
    {
        var nights = BuildLondon();
        Assert.Equal([Confidence.Normal, Confidence.Normal, Confidence.Normal, Confidence.Low, Confidence.Low, Confidence.Low, Confidence.Low],
            nights.Select(n => n.Confidence));
        Assert.Equal([Confidence.Normal, Confidence.Normal, Confidence.Low, Confidence.Low, Confidence.Low, Confidence.Low, Confidence.Low],
            nights.Select(n => n.SeeingConfidence));
    }

    /// <summary>Test: Limiting factor ignores hour at window end.</summary>
    [Fact]
    public void LimitingFactorIgnoresHourAtWindowEnd()
    {
        var hours = new[]
        {
            Builders.Hour(Builders.T0, Rating.Good, L.Seeing),
            Builders.Hour(Builders.T0 + 3600, Rating.Good, L.Transparency),
            Builders.Hour(Builders.T0 + 7200, Rating.Poor, L.Transparency),
        };
        var score = ForecastBuilder.NightScoreOf(hours, h => h.Planetary);
        Assert.Equal(new Interval(Builders.T0, Builders.T0 + 7200), score.Window);
        Assert.Equal(L.Seeing, score.LimitingFactor);
    }

    /// <summary>Test: A Bad night whose clearest hour is held back by something other than cloud names that factor.</summary>
    [Fact]
    public void LimitingFactorComesFromTheClearestHours()
    {
        /// <summary>A Bad hour with this cloud and limiting factor.</summary>
        /// <param name="offset">Hours after the first hour.</param>
        /// <param name="cloud">Total cloud, percent (0 to 100).</param>
        /// <param name="factor">What limits its scores.</param>
        /// <returns>The hour.</returns>
        static HourForecast Hour(int offset, double cloud, L factor)
        {
            var h = Builders.Hour(Builders.T0 + offset * 3600.0, Rating.Bad, factor);
            return h with { Weather = h.Weather with { CloudCover = cloud } };
        }
        var hours = new[] { Hour(0, 100, L.Cloud(100)), Hour(1, 0, L.JetStream(40)), Hour(2, 100, L.Cloud(100)) };
        var score = ForecastBuilder.NightScoreOf(hours, h => h.Planetary);
        Assert.Equal(Rating.Bad, score.Rating);
        Assert.Equal(L.JetStream(40), score.LimitingFactor);
    }

    /// <summary>
    /// Two cloudless, calm London days with no AOD, from noon on 23 December 2026. Nights the global models disagree on
    /// (a mean cloud spread of 40 points or more) are low confidence, for both scores; a close agreement leaves the
    /// confidence as it was.
    /// </summary>
    [Fact]
    public void ModelDisagreementLowersConfidence()
    {
        var (plain, now) = ClearBundle();
        var first = ForecastBuilder.Build(plain, London, now)[0];
        Assert.True(first.Confidence == Confidence.Normal && first.SeeingConfidence == Confidence.Normal && first.CloudSpread is null);
        /// <summary>The clear bundle with the same model spread in every hour.</summary>
        /// <param name="value">The spread, percentage points of cloud (0 to 100).</param>
        /// <returns>The bundle.</returns>
        ForecastBundle WithSpread(double value) => plain with { CloudSpread = plain.Weather.Hours.ToDictionary(h => h.Time, _ => value) };
        var split = ForecastBuilder.Build(WithSpread(55), London, now)[0];
        Assert.True(split.Confidence == Confidence.Low && split.SeeingConfidence == Confidence.Low);
        Assert.True(split.CloudSpread == 55 && split.ModelsDisagree);
        var close = ForecastBuilder.Build(WithSpread(15), London, now)[0];
        Assert.True(close.Confidence == Confidence.Normal && close.CloudSpread == 15 && !close.ModelsDisagree);
    }

    /// <summary>Two clear, dry days in London from noon on 23 December, and a moment three hours in.</summary>
    /// <returns>The bundle and the moment.</returns>
    private static (ForecastBundle Bundle, double Now) ClearBundle()
    {
        var start = Local(2026, 12, 23, 12, zone: "Europe/London");
        var hours = Enumerable.Range(0, 48)
            .Select(i => Hours.Plain(start + i * 3600.0, temperature: 5, dewPoint: -5, visibility: 30000)).ToList();
        return (new ForecastBundle(new WeatherForecast(Zone("Europe/London"), hours), new Dictionary<double, double>(), start),
            start + 3 * 3600);
    }

    /// <summary>Test: Smoke limits the night.</summary>
    [Fact]
    public void SmokeLimitsTheNight()
    {
        var (clear, now) = ClearBundle();
        var aerosol = clear.Weather.Hours.Select((h, i) => (h.Time, Value: new[] { 1.5, 1.6, 1.7 }[i % 3]))
            .ToDictionary(p => p.Time, p => p.Value);
        var smoky = clear with { Aerosol = aerosol };
        foreach (var options in new[] { new ScoringOptions(), new ScoringOptions(IgnoreMoon: true) })
        {
            var night = ForecastBuilder.Build(smoky, London, now, options: options)[0];
            Assert.True(night.Hours.Count > 3);
            foreach (var hour in night.Hours)
            {
                Assert.Equal(aerosol[hour.Time], hour.AerosolOpticalDepth);
                Assert.Equal(Rating.Bad, hour.DeepSky.Rating);
                Assert.True(hour.Planetary.Rating <= Rating.Poor);
            }
            Assert.Equal(Rating.Bad, night.DeepSky.Rating);
            Assert.Equal(L.Haze(1.7), night.DeepSky.LimitingFactor);
        }
    }

    /// <summary>Test: Missing aod leaves scores unchanged.</summary>
    [Fact]
    public void MissingAodLeavesScoresUnchanged()
    {
        var (clear, now) = ClearBundle();
        var night = ForecastBuilder.Build(clear, London, now)[0];
        Assert.NotEmpty(night.Hours);
        foreach (var hour in night.Hours)
        {
            Assert.Null(hour.AerosolOpticalDepth);
            var darkness = Scoring.Darkness(hour.SunAltitude, hour.MoonAltitude, hour.MoonIllumination);
            Assert.Equal(Scoring.DeepSky(hour.Weather.CloudCover, hour.Transparency, darkness), hour.DeepSky);
            Assert.Equal(Scoring.Planetary(hour.Weather.CloudCover, hour.SunAltitude, hour.Seeing, hour.Transparency), hour.Planetary);
            Assert.NotEqual(FactorKind.Haze, hour.DeepSky.LimitingFactor.Kind);
            Assert.NotEqual(FactorKind.Haze, hour.Planetary.LimitingFactor.Kind);
        }
    }

    /// <summary>The deep-sky limiting factor of a Poor night whose hours are limited by these factors.</summary>
    /// <param name="factors">The limiting factors of the window's hours.</param>
    /// <returns>The night's limiting factor.</returns>
    private static L Reason(params L[] factors) =>
        ForecastBuilder.NightScoreOf(factors.Select((f, i) => Builders.Hour(Builders.T0 + i * 3600.0, Rating.Poor, f)).ToList(),
            h => h.DeepSky).LimitingFactor;

    /// <summary>Test: Night reason counts afactor across values and shows the most severe.</summary>
    [Fact]
    public void NightReasonCountsAFactorAcrossValuesAndShowsTheMostSevere()
    {
        Assert.Equal(FactorKind.Haze, Reason(L.Moon(50), L.Haze(0.6), L.Haze(0.7), L.Moon(50), L.Haze(0.8)).Kind);
        Assert.Equal(L.Cloud(62), Reason(L.Cloud(25), L.Cloud(62), L.Cloud(51)));
        Assert.Equal(L.Haze(0.9), Reason(L.Haze(0.6), L.Haze(0.9), L.Haze(0.7)));
        Assert.Equal(L.JetStream(55), Reason(L.JetStream(40), L.JetStream(55)));
        Assert.Equal(L.Gusts(14), Reason(L.Gusts(9), L.Gusts(14), L.Gusts(11)));
        Assert.Equal(L.Moon(72), Reason(L.Moon(70), L.Moon(72)));
        var hours = new[]
        {
            Builders.Hour(Builders.T0, Rating.Poor, L.Cloud(30)),
            Builders.Hour(Builders.T0 + 3600, Rating.Poor, L.Cloud(55)),
            Builders.Hour(Builders.T0 + 7200, Rating.Bad, L.Cloud(95)),
        };
        Assert.Equal(L.Cloud(55), ForecastBuilder.NightScoreOf(hours, h => h.DeepSky).LimitingFactor);
    }

    /// <summary>Test: Night rating equals best window rating.</summary>
    [Fact]
    public void NightRatingEqualsBestWindowRating()
    {
        foreach (var night in BuildLondon())
        {
            var planetary = BestWindow.Find(night.Hours.Select(h => (h.Time, h.Planetary.Rating)).ToList());
            var deep = BestWindow.Find(night.Hours.Select(h => (h.Time, h.DeepSky.Rating)).ToList());
            Assert.Equal(planetary?.Rating ?? Rating.Bad, night.Planetary.Rating);
            Assert.Equal(planetary?.Interval, night.Planetary.Window);
            Assert.Equal(deep?.Rating ?? Rating.Bad, night.DeepSky.Rating);
        }
    }

    /// <summary>Test: Past hours are dropped.</summary>
    [Fact]
    public void PastHoursAreDropped()
    {
        var (_, now) = LondonBundle();
        Assert.All(BuildLondon().SelectMany(n => n.Hours), h => Assert.True(h.Time >= now - 3600));
    }

    /// <summary>Test: First night follows the time of day.</summary>
    [Fact]
    public void FirstNightFollowsTheTimeOfDay()
    {
        var (_, afternoon) = LondonBundle();
        var morning = afternoon - 6 * 3600;  // 09:00 local
        var nights = BuildLondon(morning);
        Assert.Equal(7, nights.Count);
        Assert.Equal(LocalDay(morning, "Europe/London"), nights[0].Window.EveningDate);
        Assert.Equal(Confidence.Low, nights[3].Confidence);

        var beforeDawn = afternoon - 13 * 3600;  // 02:00 local
        nights = BuildLondon(beforeDawn);
        Assert.Equal(7, nights.Count);
        Assert.Equal(LocalDay(beforeDawn - 86_400, "Europe/London"), nights[0].Window.EveningDate);
        Assert.NotEmpty(nights[0].Hours);

        Assert.Equal(LocalDay(afternoon, "Europe/London"), BuildLondon()[0].Window.EveningDate);
    }

    /// <summary>Test: Midnight sun afternoon keeps tonight and is bad for deep sky.</summary>
    [Fact]
    public void MidnightSunAfternoonKeepsTonightAndIsBadForDeepSky()
    {
        var start = Local(2026, 6, 20, 0, zone: "Europe/Oslo");
        var empty = new ForecastBundle(new WeatherForecast(Zone("Europe/Oslo"), []), new Dictionary<double, double>(), start);
        var nights = ForecastBuilder.Build(empty, Tromso, start + 15 * 3600);
        Assert.Equal(7, nights.Count);
        Assert.Equal(LocalDay(start + 15 * 3600, "Europe/Oslo"), nights[0].Window.EveningDate);

        var hours = Enumerable.Range(0, 96)
            .Select(i => Hours.Plain(start + i * 3600.0, temperature: 12, dewPoint: 2, wind: 2, gusts: 3, visibility: 30000)).ToList();
        var bundle = empty with { Weather = new WeatherForecast(Zone("Europe/Oslo"), hours) };
        var night = ForecastBuilder.Build(bundle, Tromso, start + 13 * 3600)[0];
        Assert.Equal(Darkness.None, night.Window.Darkness);
        Assert.Equal(new NightScore(Rating.Bad, null, L.Twilight), night.DeepSky);
    }

    /// <summary>Test: Moon limits deep sky unless ignored.</summary>
    [Fact]
    public void MoonLimitsDeepSkyUnlessIgnored()
    {
        var (bundle, now) = ClearBundle();
        var withMoon = ForecastBuilder.Build(bundle, London, now)[0];
        var ignoring = ForecastBuilder.Build(bundle, London, now, options: new ScoringOptions(IgnoreMoon: true))[0];
        Assert.Equal(withMoon.Hours.Select(h => h.Time), ignoring.Hours.Select(h => h.Time));
        var index = withMoon.Hours.ToList().FindIndex(h => h.SunAltitude < -18 && h.MoonAltitude > 20);
        Assert.True(index >= 0);
        var (moonlit, dark) = (withMoon.Hours[index], ignoring.Hours[index]);
        Assert.Equal(FactorKind.Moon, moonlit.DeepSky.LimitingFactor.Kind);
        Assert.Equal(new Score(Rating.Excellent, L.None), dark.DeepSky);
        Assert.Equal(moonlit.MoonAltitude, dark.MoonAltitude);
        Assert.Equal(FactorKind.Moon, withMoon.DeepSky.LimitingFactor.Kind);
        Assert.DoesNotContain(ignoring.Hours, h => h.DeepSky.LimitingFactor.Kind == FactorKind.Moon);
        Assert.True(ignoring.DeepSky.Rating > withMoon.DeepSky.Rating);
        Assert.Equal(withMoon.Hours.Select(h => h.Planetary), ignoring.Hours.Select(h => h.Planetary));
        Assert.Equal(withMoon.Planetary, ignoring.Planetary);
        Assert.False(new ScoringOptions().IgnoreMoon);
    }
}

// Ported from TonightSummaryTests.swift.
/// <summary>Tests for Tonight summary.</summary>
public class TonightSummaryTests
{
    /// <summary>The first night's start.</summary>
    private const double Base = Builders.T0;

    /// <summary>A night <c>day</c> days after the first (9 December 2026).</summary>
    /// <param name="day">Days after the first night.</param>
    /// <param name="withHours">Whether it has an hour; true by default.</param>
    /// <param name="zone">The IANA time zone id.</param>
    /// <returns>The night.</returns>
    private static NightForecast N(int day, bool withHours = true, string zone = "UTC") =>
        Builders.Night(Base + day * 86_400.0, new LocalDate(2026, 12, 9 + day), zone, withHours);

    /// <summary>A saved place.</summary>
    private static readonly Place Home = new(Guid.NewGuid(), "Home", Coordinate.Create(51, 0)!.Value);

    /// <summary>Tonight's summary from these nights.</summary>
    /// <param name="nights">The nights, tonight first.</param>
    /// <param name="fetchedAt">When the forecast was fetched; <c>Base</c> by default.</param>
    /// <param name="failed">Whether the last fetch failed.</param>
    /// <param name="now">The current time; <c>Base</c> by default.</param>
    /// <param name="place">The place; Home by default.</param>
    /// <returns>The summary, or null.</returns>
    private static TonightSummary? Make(IReadOnlyList<NightForecast> nights, double? fetchedAt = null, bool failed = false,
        double? now = null, Place? place = null) =>
        TonightSummary.Make(place ?? Home, nights, fetchedAt ?? Base, failed, now ?? Base);

    /// <summary>Test: Picks tonight and the two after.</summary>
    [Fact]
    public void PicksTonightAndTheTwoAfter()
    {
        var withGap = new[] { N(0, false), N(1), N(2) };
        Assert.Equal(withGap[1], Make(withGap)!.Night);
        var five = Enumerable.Range(0, 5).Select(d => N(d)).ToList();
        var summary = Make(five)!;
        Assert.Equal(five[0], summary.Night);
        Assert.Equal([five[1], five[2]], summary.NextNights);
        Assert.Null(Make([N(0, false), N(1, false)]));
        Assert.Null(Make([]));
    }

    /// <summary>Test: Stale only when fetch failed and older than six hours.</summary>
    [Fact]
    public void StaleOnlyWhenFetchFailedAndOlderThanSixHours()
    {
        var nights = new[] { N(0) };
        var now = Base + 100_000;
        Assert.True(Make(nights, now - (6 * 3600 + 1), true, now)!.IsStale);
        Assert.False(Make(nights, now - 5 * 3600, true, now)!.IsStale);
        Assert.False(Make(nights, now - 10 * 3600, false, now)!.IsStale);
    }

    /// <summary>Test: Place zone is kept.</summary>
    [Fact]
    public void PlaceZoneIsKept()
    {
        var sydney = new Place(Guid.NewGuid(), "Sydney", Coordinate.Create(51, 0)!.Value);
        var summary = Make([N(0, zone: "Australia/Sydney")], place: sydney)!;
        Assert.Equal("Australia/Sydney", summary.TimeZone.Id);
        Assert.Equal((sydney.Id, "Sydney"), (summary.PlaceId, summary.PlaceName));
    }

    /// <summary>Test: Advanced moves to the next dark night.</summary>
    [Fact]
    public void AdvancedMovesToTheNextDarkNight()
    {
        var nights = Enumerable.Range(0, 5).Select(d => N(d)).ToList();
        var summary = Make(nights, Base - 7 * 3600, true)!;
        Assert.Equal([nights[1], nights[2]], summary.NextNights);
        var next = summary.Advanced()!;
        Assert.Equal(nights[1], next.Night);
        Assert.Equal([nights[2], nights[3]], next.NextNights);
        Assert.True(next.FetchedAt == summary.FetchedAt && next.IsStale && summary.IsStale);
        Assert.True(next.PlaceId == summary.PlaceId && next.TimeZone.Id == summary.TimeZone.Id);
        var third = next.Advanced()!;
        Assert.Equal([nights[3], nights[4]], third.NextNights);
        var fourth = third.Advanced()!;
        Assert.Equal([nights[4]], fourth.NextNights);
        var last = fourth.Advanced()!;
        Assert.Equal(nights[4], last.Night);
        Assert.Empty(last.NextNights);
        Assert.Null(last.Advanced());
    }

    /// <summary>Test: Advanced skips nights without dark hours.</summary>
    [Fact]
    public void AdvancedSkipsNightsWithoutDarkHours()
    {
        var nights = new[] { N(0), N(1, false), N(2) };
        var next = Make(nights)!.Advanced()!;
        Assert.Equal(nights[2], next.Night);
        Assert.Empty(next.NextNights);
        Assert.Null(Make([N(0), N(1, false)])!.Advanced());
    }

    /// <summary>Test: Marked stale changes only the flag.</summary>
    [Fact]
    public void MarkedStaleChangesOnlyTheFlag()
    {
        var fresh = Make([N(0), N(1)])!;
        var stale = fresh.MarkedStale();
        Assert.True(stale.IsStale && !fresh.IsStale);
        Assert.Equal(fresh.Night, stale.Night);
        Assert.Equal(fresh.NextNights, stale.NextNights);
        Assert.Equal(6 * 3600, TonightSummary.StaleAfter);
    }
}

// Ported from NotificationDeciderTests.swift.
/// <summary>Tests for Notification decider.</summary>
public class NotificationDeciderTests
{
    /// <summary>The place the alerts are for.</summary>
    private static readonly Guid PlaceId = Guid.Parse("11111111-2222-3333-4444-555555555555");
    /// <summary>The night's evening, Unix seconds.</summary>
    private const double Evening = Builders.T0;

    /// <summary>A span from the evening.</summary>
    /// <param name="hours">Its length, hours.</param>
    /// <param name="startOffset">Hours after the evening it starts; 0 by default.</param>
    /// <returns>The span.</returns>
    private static Interval Span(double hours, double startOffset = 0) =>
        new(Evening + startOffset * 3600, Evening + startOffset * 3600 + hours * 3600);

    /// <summary>Tonight with these scores and no hours.</summary>
    /// <param name="planetary">The planetary score.</param>
    /// <param name="deepSky">The deep-sky score.</param>
    /// <returns>The night.</returns>
    private static NightForecast Night(NightScore planetary, NightScore deepSky) =>
        Builders.Night(Evening, new LocalDate(2026, 12, 9), planetary: planetary, deepSky: deepSky, withHours: false);

    /// <summary>A night score with a window from the evening.</summary>
    /// <param name="rating">The rating.</param>
    /// <param name="hours">The window's length in hours, or null for no window.</param>
    /// <param name="startOffset">Hours after the evening the window starts.</param>
    /// <returns>The score.</returns>
    private static NightScore S(Rating rating, double? hours = 3, double startOffset = 0) =>
        new(rating, hours is { } h ? Span(h, startOffset) : null, L.None);

    /// <summary>An enabled rule.</summary>
    /// <param name="kind">Which score it watches; either by default.</param>
    /// <param name="threshold">The lowest rating worth an alert; Good by default.</param>
    /// <returns>The rule.</returns>
    private static NotificationRule Enabled(ScoreKind kind = ScoreKind.Either, Rating threshold = Rating.Good) =>
        new(Enabled: true, ScoreKind: kind, Threshold: threshold);

    /// <summary>The decider's alert for tonight.</summary>
    /// <param name="n">The night.</param>
    /// <param name="rule">The alert rule.</param>
    /// <param name="sent">Keys of alerts already sent.</param>
    /// <returns>The alert, or null.</returns>
    private static NotificationDecision? Decide(NightForecast n, NotificationRule rule, params string[] sent) =>
        NotificationDecider.Decide(n, PlaceId, rule, sent.ToHashSet());

    /// <summary>Test: Default rule is disabled.</summary>
    [Fact]
    public void DefaultRuleIsDisabled() =>
        Assert.Equal(new NotificationRule(false, null, ScoreKind.Either, Rating.Good, 16, 0), new NotificationRule());

    /// <summary>Test: Nothing fires when disabled below threshold or short.</summary>
    [Fact]
    public void NothingFiresWhenDisabledBelowThresholdOrShort()
    {
        Assert.Null(Decide(Night(S(Rating.Excellent), S(Rating.Excellent)), new NotificationRule()));
        Assert.Null(Decide(Night(S(Rating.Fair), S(Rating.Fair)), Enabled()));
        Assert.Null(Decide(Night(S(Rating.Excellent, 1), S(Rating.Excellent, 1)), Enabled()));
        Assert.Null(Decide(Night(S(Rating.Excellent, null), S(Rating.Excellent, null)), Enabled()));
        Assert.Null(Decide(Night(S(Rating.Excellent), S(Rating.Poor)), Enabled(ScoreKind.DeepSky)));
    }

    /// <summary>Test: Two hour good window fires.</summary>
    [Fact]
    public void TwoHourGoodWindowFires()
    {
        var d = Decide(Night(S(Rating.Good, 2), S(Rating.Poor)), Enabled())!.Value;
        Assert.Equal(new NotificationDecision(ScoreKind.Planetary, Rating.Good, Span(2),
            "11111111-2222-3333-4444-555555555555-2026-12-09", new LocalDate(2026, 12, 9)), d);
    }

    /// <summary>Test: Either picks the higher long enough candidate.</summary>
    [Fact]
    public void EitherPicksTheHigherLongEnoughCandidate()
    {
        var d = Decide(Night(S(Rating.Good), S(Rating.Excellent)), Enabled())!.Value;
        Assert.Equal((ScoreKind.DeepSky, Rating.Excellent), (d.Kind, d.Rating));
        Assert.Equal(ScoreKind.Planetary, Decide(Night(S(Rating.Good), S(Rating.Good)), Enabled())!.Value.Kind);
        Assert.Equal(ScoreKind.Planetary, Decide(Night(S(Rating.Good), S(Rating.Excellent, 1)), Enabled())!.Value.Kind);
    }

    /// <summary>Test: Already sent suppresses.</summary>
    [Fact]
    public void AlreadySentSuppresses()
    {
        var n = Night(S(Rating.Excellent), S(Rating.Excellent));
        Assert.Null(Decide(n, Enabled(), "11111111-2222-3333-4444-555555555555-2026-12-09"));
        Assert.NotNull(Decide(n, Enabled(), "other"));
    }

    /// <summary>Test: Pre dawn window still fires.</summary>
    [Fact]
    public void PreDawnWindowStillFires() =>
        Assert.Equal(Span(3, 7), Decide(Night(S(Rating.Poor), S(Rating.Good, 3, 7)), Enabled())!.Value.Window);

    // Best night this week (mirrors the Kit's tests).

    /// <summary>A week of nights with these deep-sky ratings (Bad planetary), each with a 3 h window.</summary>
    /// <param name="ratings">Each night's deep-sky rating, tonight first.</param>
    /// <param name="confidence">The confidence of the fourth night onward.</param>
    /// <returns>The nights.</returns>
    private static IReadOnlyList<NightForecast> Week(Rating[] ratings, Confidence confidence = Confidence.Normal) =>
        ratings.Select((rating, i) => Night(S(Rating.Bad), new NightScore(rating, Span(3, i * 24), L.None)) with
        {
            Window = Night(S(Rating.Bad), S(Rating.Bad)).Window with { EveningDate = new LocalDate(2026, 12, 9 + i), Start = Evening + i * 86_400 },
            Confidence = i >= 3 ? confidence : Confidence.Normal,
        }).ToList();

    /// <summary>A deep-sky rule with the best night of the week on.</summary>
    /// <param name="threshold">The lowest rating worth an alert; Good by default.</param>
    /// <returns>The rule.</returns>
    private static NotificationRule BestRule(Rating threshold = Rating.Good) =>
        Enabled(ScoreKind.DeepSky, threshold) with { BestNightOfWeek = true };

    /// <summary>The decider's best night of the week.</summary>
    /// <param name="nights">The nights, tonight first.</param>
    /// <param name="rule">The alert rule.</param>
    /// <param name="sent">Keys of alerts already sent.</param>
    /// <returns>The alert, or null.</returns>
    private static NotificationDecision? Best(IReadOnlyList<NightForecast> nights, NotificationRule rule, params string[] sent) =>
        NotificationDecider.BestNight(nights, PlaceId, rule, sent.ToHashSet());

    /// <summary>Test: Best night is the highest later night.</summary>
    [Fact]
    public void BestNightIsTheHighestLaterNight()
    {
        var best = Best(Week([Rating.Fair, Rating.Good, Rating.Excellent, Rating.Good]), BestRule())!.Value;
        Assert.Equal(Rating.Excellent, best.Rating);
        Assert.Equal(ScoreKind.DeepSky, best.Kind);
        Assert.Equal(new LocalDate(2026, 12, 11), best.EveningDate);
        Assert.Equal("best-11111111-2222-3333-4444-555555555555-2026-12-11", best.NightKey);
    }

    /// <summary>Test: Best night needs the option and beats tonight.</summary>
    [Fact]
    public void BestNightNeedsTheOptionAndBeatsTonight()
    {
        Assert.Null(Best(Week([Rating.Fair, Rating.Excellent]), BestRule() with { BestNightOfWeek = false }));
        Assert.Null(Best(Week([Rating.Fair, Rating.Excellent]), BestRule() with { Enabled = false }));
        Assert.Null(Best(Week([Rating.Excellent, Rating.Good, Rating.Excellent]), BestRule()));
        Assert.Null(Best(Week([Rating.Bad, Rating.Fair, Rating.Fair]), BestRule()));
        Assert.Null(Best(Week([Rating.Fair, Rating.Good, Rating.Excellent]), BestRule(), "best-11111111-2222-3333-4444-555555555555-2026-12-11"));
    }

    /// <summary>Test: Best night prefers the earliest confident night.</summary>
    [Fact]
    public void BestNightPrefersTheEarliestConfidentNight() =>
        Assert.Equal(new LocalDate(2026, 12, 10),
            Best(Week([Rating.Fair, Rating.Good, Rating.Good, Rating.Excellent], Confidence.Low), BestRule())!.Value.EveningDate);

    /// <summary>Test: Old rule reads with best night off.</summary>
    [Fact]
    public void OldRuleReadsWithBestNightOff()
    {
        var rule = System.Text.Json.JsonSerializer.Deserialize<NotificationRule>(
            """{"Enabled":true,"ScoreKind":2,"Threshold":4,"Hour":16,"Minute":0}""")!;
        Assert.True(rule.Enabled);
        Assert.False(rule.BestNightOfWeek);
    }
}

// Ported from WidgetLogicTests.swift (place resolution).
/// <summary>Tests for Widget place.</summary>
public class WidgetPlaceTests
{
    /// <summary>A saved place.</summary>
    private static readonly Place A = new(Guid.NewGuid(), "A", Coordinate.Create(51, 0)!.Value);
    /// <summary>Another saved place.</summary>
    private static readonly Place B = new(Guid.NewGuid(), "B", Coordinate.Create(40, 3)!.Value);
    /// <summary>The current location.</summary>
    private static readonly Place Here = new(Guid.NewGuid(), "Here", Coordinate.Create(10, 10)!.Value, true);

    /// <summary>Test: Resolve same as app.</summary>
    [Fact]
    public void ResolveSameAsApp()
    {
        Assert.Equal(B, WidgetPlace.Resolve(WidgetPlaceChoice.SameAsApp, Here, [A, B], B.Id));
        Assert.Equal(Here, WidgetPlace.Resolve(WidgetPlaceChoice.SameAsApp, Here, [A, B], Here.Id));
        Assert.Equal(Here, WidgetPlace.Resolve(WidgetPlaceChoice.SameAsApp, Here, [A, B], null));
        Assert.Equal(A, WidgetPlace.Resolve(WidgetPlaceChoice.SameAsApp, null, [A, B], Guid.NewGuid()));
    }

    /// <summary>Test: Resolve falls back when saved deleted.</summary>
    [Fact]
    public void ResolveFallsBackWhenSavedDeleted()
    {
        Assert.Equal(B, WidgetPlace.Resolve(WidgetPlaceChoice.Saved(B.Id), Here, [A, B], null));
        Assert.Equal(A, WidgetPlace.Resolve(WidgetPlaceChoice.Saved(Guid.NewGuid()), Here, [A, B], A.Id));
        Assert.Equal(A, WidgetPlace.Resolve(WidgetPlaceChoice.Saved(Guid.NewGuid()), null, [A, B], null));
    }

    /// <summary>Test: Resolve current without fix uses first saved.</summary>
    [Fact]
    public void ResolveCurrentWithoutFixUsesFirstSaved()
    {
        Assert.Equal(Here, WidgetPlace.Resolve(WidgetPlaceChoice.CurrentLocation, Here, [A], A.Id));
        Assert.Equal(A, WidgetPlace.Resolve(WidgetPlaceChoice.CurrentLocation, null, [A, B], B.Id));
    }

    /// <summary>Test: Resolve no places is null.</summary>
    [Fact]
    public void ResolveNoPlacesIsNull()
    {
        foreach (var choice in new[] { WidgetPlaceChoice.SameAsApp, WidgetPlaceChoice.CurrentLocation, WidgetPlaceChoice.Saved(Guid.NewGuid()) })
            Assert.Null(WidgetPlace.Resolve(choice, null, [], null));
    }
}
