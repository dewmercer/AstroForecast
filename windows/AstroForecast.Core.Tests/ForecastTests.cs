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

internal static class Builders
{
    public const double T0 = 1_800_000_000;
    private static readonly SeeingEstimate GoodSeeing = new(Rating.Good, 1, 2, null, null);

    public static HourForecast Hour(double time, Rating rating = Rating.Good, L? factor = null)
    {
        var score = new Score(rating, factor ?? L.None);
        return new HourForecast(time, Hours.Plain(time), GoodSeeing, Rating.Good, false, -30, -10, 0, score, score);
    }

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
public class ForecastBuilderTests
{
    private static readonly Coordinate London = Coordinate.Create(51.51, -0.13)!.Value;
    private static readonly Coordinate Tromso = Coordinate.Create(69.65, 18.96)!.Value;

    private static (ForecastBundle Bundle, double Now) LondonBundle()
    {
        var weather = OpenMeteoDecoder.Forecast(Fixtures.Read("forecast-london"));
        var aerosol = AirQualityDecoder.AerosolOpticalDepth(Fixtures.Read("air-quality-london"));
        var first = weather.Hours[0].Time;
        return (new ForecastBundle(weather, aerosol, first), first + 15 * 3600);
    }

    private static IReadOnlyList<NightForecast> BuildLondon(double? now = null, ScoringOptions? options = null)
    {
        var (bundle, afternoon) = LondonBundle();
        return ForecastBuilder.Build(bundle, London, now ?? afternoon, options: options);
    }

    private static LocalDate LocalDay(double time, string zone) => NightCalendar.ToInstant(time).InZone(Zone(zone)).Date;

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

    [Fact]
    public void EachNightHasItsMoonRiseAndSet()
    {
        var nights = BuildLondon();
        foreach (var night in nights)
            Assert.Equal(Lunar.RiseAndSet(new Interval(night.Window.Start, night.Window.End), London), night.Moon);
        Assert.Contains(nights, n => n.Moon.Events.Count > 0);
    }

    [Fact]
    public void ConfidenceBands()
    {
        var nights = BuildLondon();
        Assert.Equal([Confidence.Normal, Confidence.Normal, Confidence.Normal, Confidence.Low, Confidence.Low, Confidence.Low, Confidence.Low],
            nights.Select(n => n.Confidence));
        Assert.Equal([Confidence.Normal, Confidence.Normal, Confidence.Low, Confidence.Low, Confidence.Low, Confidence.Low, Confidence.Low],
            nights.Select(n => n.SeeingConfidence));
    }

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

    /// Two cloudless, calm London days with no AOD, from noon on 23 December 2026.
    /// Nights the global models disagree on (a mean cloud spread of 40 points or more) are low confidence, for
    /// both scores; a close agreement leaves the confidence as it was.
    [Fact]
    public void ModelDisagreementLowersConfidence()
    {
        var (plain, now) = ClearBundle();
        var first = ForecastBuilder.Build(plain, London, now)[0];
        Assert.True(first.Confidence == Confidence.Normal && first.SeeingConfidence == Confidence.Normal && first.CloudSpread is null);
        ForecastBundle WithSpread(double value) => plain with { CloudSpread = plain.Weather.Hours.ToDictionary(h => h.Time, _ => value) };
        var split = ForecastBuilder.Build(WithSpread(55), London, now)[0];
        Assert.True(split.Confidence == Confidence.Low && split.SeeingConfidence == Confidence.Low);
        Assert.True(split.CloudSpread == 55 && split.ModelsDisagree);
        var close = ForecastBuilder.Build(WithSpread(15), London, now)[0];
        Assert.True(close.Confidence == Confidence.Normal && close.CloudSpread == 15 && !close.ModelsDisagree);
    }

    private static (ForecastBundle Bundle, double Now) ClearBundle()
    {
        var start = Local(2026, 12, 23, 12, zone: "Europe/London");
        var hours = Enumerable.Range(0, 48)
            .Select(i => Hours.Plain(start + i * 3600.0, temperature: 5, dewPoint: -5, visibility: 30000)).ToList();
        return (new ForecastBundle(new WeatherForecast(Zone("Europe/London"), hours), new Dictionary<double, double>(), start),
            start + 3 * 3600);
    }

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

    private static L Reason(params L[] factors) =>
        ForecastBuilder.NightScoreOf(factors.Select((f, i) => Builders.Hour(Builders.T0 + i * 3600.0, Rating.Poor, f)).ToList(),
            h => h.DeepSky).LimitingFactor;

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

    [Fact]
    public void PastHoursAreDropped()
    {
        var (_, now) = LondonBundle();
        Assert.All(BuildLondon().SelectMany(n => n.Hours), h => Assert.True(h.Time >= now - 3600));
    }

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
public class TonightSummaryTests
{
    private const double Base = Builders.T0;

    private static NightForecast N(int day, bool withHours = true, string zone = "UTC") =>
        Builders.Night(Base + day * 86_400.0, new LocalDate(2026, 12, 9 + day), zone, withHours);

    private static readonly Place Home = new(Guid.NewGuid(), "Home", Coordinate.Create(51, 0)!.Value);

    private static TonightSummary? Make(IReadOnlyList<NightForecast> nights, double? fetchedAt = null, bool failed = false,
        double? now = null, Place? place = null) =>
        TonightSummary.Make(place ?? Home, nights, fetchedAt ?? Base, failed, now ?? Base);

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

    [Fact]
    public void StaleOnlyWhenFetchFailedAndOlderThanSixHours()
    {
        var nights = new[] { N(0) };
        var now = Base + 100_000;
        Assert.True(Make(nights, now - (6 * 3600 + 1), true, now)!.IsStale);
        Assert.False(Make(nights, now - 5 * 3600, true, now)!.IsStale);
        Assert.False(Make(nights, now - 10 * 3600, false, now)!.IsStale);
    }

    [Fact]
    public void PlaceZoneIsKept()
    {
        var sydney = new Place(Guid.NewGuid(), "Sydney", Coordinate.Create(51, 0)!.Value);
        var summary = Make([N(0, zone: "Australia/Sydney")], place: sydney)!;
        Assert.Equal("Australia/Sydney", summary.TimeZone.Id);
        Assert.Equal((sydney.Id, "Sydney"), (summary.PlaceId, summary.PlaceName));
    }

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

    [Fact]
    public void AdvancedSkipsNightsWithoutDarkHours()
    {
        var nights = new[] { N(0), N(1, false), N(2) };
        var next = Make(nights)!.Advanced()!;
        Assert.Equal(nights[2], next.Night);
        Assert.Empty(next.NextNights);
        Assert.Null(Make([N(0), N(1, false)])!.Advanced());
    }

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
public class NotificationDeciderTests
{
    private static readonly Guid PlaceId = Guid.Parse("11111111-2222-3333-4444-555555555555");
    private const double Evening = Builders.T0;

    private static Interval Span(double hours, double startOffset = 0) =>
        new(Evening + startOffset * 3600, Evening + startOffset * 3600 + hours * 3600);

    private static NightForecast Night(NightScore planetary, NightScore deepSky) =>
        Builders.Night(Evening, new LocalDate(2026, 12, 9), planetary: planetary, deepSky: deepSky, withHours: false);

    private static NightScore S(Rating rating, double? hours = 3, double startOffset = 0) =>
        new(rating, hours is { } h ? Span(h, startOffset) : null, L.None);

    private static NotificationRule Enabled(ScoreKind kind = ScoreKind.Either, Rating threshold = Rating.Good) =>
        new(Enabled: true, ScoreKind: kind, Threshold: threshold);

    private static NotificationDecision? Decide(NightForecast n, NotificationRule rule, params string[] sent) =>
        NotificationDecider.Decide(n, PlaceId, rule, sent.ToHashSet());

    [Fact]
    public void DefaultRuleIsDisabled() =>
        Assert.Equal(new NotificationRule(false, null, ScoreKind.Either, Rating.Good, 16, 0), new NotificationRule());

    [Fact]
    public void NothingFiresWhenDisabledBelowThresholdOrShort()
    {
        Assert.Null(Decide(Night(S(Rating.Excellent), S(Rating.Excellent)), new NotificationRule()));
        Assert.Null(Decide(Night(S(Rating.Fair), S(Rating.Fair)), Enabled()));
        Assert.Null(Decide(Night(S(Rating.Excellent, 1), S(Rating.Excellent, 1)), Enabled()));
        Assert.Null(Decide(Night(S(Rating.Excellent, null), S(Rating.Excellent, null)), Enabled()));
        Assert.Null(Decide(Night(S(Rating.Excellent), S(Rating.Poor)), Enabled(ScoreKind.DeepSky)));
    }

    [Fact]
    public void TwoHourGoodWindowFires()
    {
        var d = Decide(Night(S(Rating.Good, 2), S(Rating.Poor)), Enabled())!.Value;
        Assert.Equal(new NotificationDecision(ScoreKind.Planetary, Rating.Good, Span(2),
            "11111111-2222-3333-4444-555555555555-2026-12-09", new LocalDate(2026, 12, 9)), d);
    }

    [Fact]
    public void EitherPicksTheHigherLongEnoughCandidate()
    {
        var d = Decide(Night(S(Rating.Good), S(Rating.Excellent)), Enabled())!.Value;
        Assert.Equal((ScoreKind.DeepSky, Rating.Excellent), (d.Kind, d.Rating));
        Assert.Equal(ScoreKind.Planetary, Decide(Night(S(Rating.Good), S(Rating.Good)), Enabled())!.Value.Kind);
        Assert.Equal(ScoreKind.Planetary, Decide(Night(S(Rating.Good), S(Rating.Excellent, 1)), Enabled())!.Value.Kind);
    }

    [Fact]
    public void AlreadySentSuppresses()
    {
        var n = Night(S(Rating.Excellent), S(Rating.Excellent));
        Assert.Null(Decide(n, Enabled(), "11111111-2222-3333-4444-555555555555-2026-12-09"));
        Assert.NotNull(Decide(n, Enabled(), "other"));
    }

    [Fact]
    public void PreDawnWindowStillFires() =>
        Assert.Equal(Span(3, 7), Decide(Night(S(Rating.Poor), S(Rating.Good, 3, 7)), Enabled())!.Value.Window);

    // Best night this week (mirrors the Kit's tests).

    private static IReadOnlyList<NightForecast> Week(Rating[] ratings, Confidence confidence = Confidence.Normal) =>
        ratings.Select((rating, i) => Night(S(Rating.Bad), new NightScore(rating, Span(3, i * 24), L.None)) with
        {
            Window = Night(S(Rating.Bad), S(Rating.Bad)).Window with { EveningDate = new LocalDate(2026, 12, 9 + i), Start = Evening + i * 86_400 },
            Confidence = i >= 3 ? confidence : Confidence.Normal,
        }).ToList();

    private static NotificationRule BestRule(Rating threshold = Rating.Good) =>
        Enabled(ScoreKind.DeepSky, threshold) with { BestNightOfWeek = true };

    private static NotificationDecision? Best(IReadOnlyList<NightForecast> nights, NotificationRule rule, params string[] sent) =>
        NotificationDecider.BestNight(nights, PlaceId, rule, sent.ToHashSet());

    [Fact]
    public void BestNightIsTheHighestLaterNight()
    {
        var best = Best(Week([Rating.Fair, Rating.Good, Rating.Excellent, Rating.Good]), BestRule())!.Value;
        Assert.Equal(Rating.Excellent, best.Rating);
        Assert.Equal(ScoreKind.DeepSky, best.Kind);
        Assert.Equal(new LocalDate(2026, 12, 11), best.EveningDate);
        Assert.Equal("best-11111111-2222-3333-4444-555555555555-2026-12-11", best.NightKey);
    }

    [Fact]
    public void BestNightNeedsTheOptionAndBeatsTonight()
    {
        Assert.Null(Best(Week([Rating.Fair, Rating.Excellent]), BestRule() with { BestNightOfWeek = false }));
        Assert.Null(Best(Week([Rating.Fair, Rating.Excellent]), BestRule() with { Enabled = false }));
        Assert.Null(Best(Week([Rating.Excellent, Rating.Good, Rating.Excellent]), BestRule()));
        Assert.Null(Best(Week([Rating.Bad, Rating.Fair, Rating.Fair]), BestRule()));
        Assert.Null(Best(Week([Rating.Fair, Rating.Good, Rating.Excellent]), BestRule(), "best-11111111-2222-3333-4444-555555555555-2026-12-11"));
    }

    [Fact]
    public void BestNightPrefersTheEarliestConfidentNight() =>
        Assert.Equal(new LocalDate(2026, 12, 10),
            Best(Week([Rating.Fair, Rating.Good, Rating.Good, Rating.Excellent], Confidence.Low), BestRule())!.Value.EveningDate);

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
public class WidgetPlaceTests
{
    private static readonly Place A = new(Guid.NewGuid(), "A", Coordinate.Create(51, 0)!.Value);
    private static readonly Place B = new(Guid.NewGuid(), "B", Coordinate.Create(40, 3)!.Value);
    private static readonly Place Here = new(Guid.NewGuid(), "Here", Coordinate.Create(10, 10)!.Value, true);

    [Fact]
    public void ResolveSameAsApp()
    {
        Assert.Equal(B, WidgetPlace.Resolve(WidgetPlaceChoice.SameAsApp, Here, [A, B], B.Id));
        Assert.Equal(Here, WidgetPlace.Resolve(WidgetPlaceChoice.SameAsApp, Here, [A, B], Here.Id));
        Assert.Equal(Here, WidgetPlace.Resolve(WidgetPlaceChoice.SameAsApp, Here, [A, B], null));
        Assert.Equal(A, WidgetPlace.Resolve(WidgetPlaceChoice.SameAsApp, null, [A, B], Guid.NewGuid()));
    }

    [Fact]
    public void ResolveFallsBackWhenSavedDeleted()
    {
        Assert.Equal(B, WidgetPlace.Resolve(WidgetPlaceChoice.Saved(B.Id), Here, [A, B], null));
        Assert.Equal(A, WidgetPlace.Resolve(WidgetPlaceChoice.Saved(Guid.NewGuid()), Here, [A, B], A.Id));
        Assert.Equal(A, WidgetPlace.Resolve(WidgetPlaceChoice.Saved(Guid.NewGuid()), null, [A, B], null));
    }

    [Fact]
    public void ResolveCurrentWithoutFixUsesFirstSaved()
    {
        Assert.Equal(Here, WidgetPlace.Resolve(WidgetPlaceChoice.CurrentLocation, Here, [A], A.Id));
        Assert.Equal(A, WidgetPlace.Resolve(WidgetPlaceChoice.CurrentLocation, null, [A, B], B.Id));
    }

    [Fact]
    public void ResolveNoPlacesIsNull()
    {
        foreach (var choice in new[] { WidgetPlaceChoice.SameAsApp, WidgetPlaceChoice.CurrentLocation, WidgetPlaceChoice.Saved(Guid.NewGuid()) })
            Assert.Null(WidgetPlace.Resolve(choice, null, [], null));
    }
}
