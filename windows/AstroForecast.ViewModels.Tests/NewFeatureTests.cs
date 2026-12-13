// windows/AstroForecast.ViewModels.Tests/NewFeatureTests.cs
//
// Purpose:
//   Tests for the "What's up" wording, the best night alert, saving the observing log and its accuracy
//   lines.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Forecast;
using AstroForecast.Core.Log;
using AstroForecast.Core.Models;
using AstroForecast.Core.Notifications;
using AstroForecast.Core.Seeing;
using AstroForecast.ViewModels;
using NodaTime;
using Interval = AstroForecast.Core.Models.Interval;

namespace AstroForecast.ViewModels.Tests;

// What's up, sharing, the best-night alert, light pollution and the observing log on Windows.
/// <summary>Tests for New feature.</summary>
public class NewFeatureTests
{
    /// <summary>A UTC date and time as Unix seconds.</summary>
    /// <param name="year">The year.</param>
    /// <param name="month">The month.</param>
    /// <param name="day">The day of the month.</param>
    /// <param name="hour">The hour.</param>
    /// <returns>Unix seconds.</returns>
    private static double Utc(int year, int month, int day, int hour = 0) =>
        new LocalDateTime(year, month, day, hour, 0).InUtc().ToInstant().ToUnixTimeSeconds();

    /// <summary>Test: Detail lists whats up and shares the night.</summary>
    [Fact]
    public async Task Detail_ListsWhatsUpAndSharesTheNight()
    {
        var h = new Harness();
        await h.Nights.LoadAsync();
        var detail = h.Nights.Detail!;
        Assert.Equal("What's up", detail.SkyHeading);
        Assert.NotEmpty(detail.Sky);
        Assert.All(detail.Sky.Where(l => l.Kind == SkyLineKind.Planet), l => Assert.Contains(" · up ", l.Text));
        var lines = detail.ShareText!.Split('\n');
        Assert.Equal(detail.Title + " · London", lines[0]);
        Assert.StartsWith("Planetary: ", lines[1]);
        Assert.StartsWith("Deep sky: ", lines[2]);
        Assert.Equal("Astro Forecast · Weather data by Open-Meteo.com", lines[^1]);
    }

    /// <summary>Test: Sky text matches the apple wording.</summary>
    [Fact]
    public void SkyText_MatchesTheAppleWording()
    {
        var text = new Text(new SourceStrings(), CultureInfo.GetCultureInfo("en-GB"));
        var sky = new SkyText(text, new Formats(text, new DisplayContext(CultureInfo.GetCultureInfo("en-GB"), _ => Offset.Zero)));
        var geminids = new Core.Sky.ActiveShower(Core.Sky.MeteorShower.Geminids, new LocalDate(2026, 12, 14));
        Assert.Equal("Geminids · peak Mon 14 Dec · up to 150 an hour", sky.Shower(geminids, new LocalDate(2026, 12, 10)));
        Assert.Equal("Geminids · peak tonight · up to 150 an hour", sky.Shower(geminids, new LocalDate(2026, 12, 14)));
        var jupiter = new Core.Sky.PlanetVisibility(Core.Sky.Planet.Jupiter, new Interval(Utc(2026, 12, 10, 21), Utc(2026, 12, 11, 6)), 51.6, Utc(2026, 12, 11, 4));
        Assert.Equal("Jupiter · up 21:00–06:00 · highest 52° at 04:00", sky.Planet(jupiter, DateTimeZone.Utc));
        var andromeda = new Core.Sky.DeepSkyVisibility(Core.Sky.DeepSkyCatalog.Objects.First(o => o.Id == "M31"), 79.6, Utc(2026, 12, 10, 19));
        Assert.Equal("M31 · galaxy · highest 80° at 19:00", sky.DeepSky(andromeda, DateTimeZone.Utc));
    }

    /// <summary>A UTC night from noon on its evening, Bad for planets, with a 6 h deep-sky window.</summary>
    /// <param name="evening">The evening date.</param>
    /// <param name="deepSky">The deep-sky rating.</param>
    /// <param name="windowStart">The window's start, Unix seconds.</param>
    /// <returns>The night.</returns>
    private static NightForecast Night(LocalDate evening, Rating deepSky, double windowStart)
    {
        var start = evening.AtMidnight().InUtc().ToInstant().ToUnixTimeSeconds() + 12 * 3600;
        var window = new NightWindow(evening, start, start + 86_400, DateTimeZone.Utc, Darkness.Astronomical, null, []);
        return new NightForecast(window, [], new NightScore(Rating.Bad, null, LimitingFactor.None),
            new NightScore(deepSky, new Interval(windowStart, windowStart + 6 * 3600), LimitingFactor.None),
            Confidence.Normal, Confidence.Normal, 0, new MoonNight(false, [], null));
    }

    /// <summary>Test: Evening check announces the best night of the week.</summary>
    [Fact]
    public void EveningCheck_AnnouncesTheBestNightOfTheWeek()
    {
        var a = new AlertHarness(threshold: Rating.Good, kind: ScoreKind.DeepSky);
        a.H.Store.UpdateSettings(s => s with { NotificationRule = s.NotificationRule with { BestNightOfWeek = true } });
        IReadOnlyList<NightForecast> nights =
        [
            Night(new LocalDate(2026, 12, 10), Rating.Poor, Utc(2026, 12, 10, 22)),
            Night(new LocalDate(2026, 12, 11), Rating.Good, Utc(2026, 12, 11, 22)),
            Night(new LocalDate(2026, 12, 12), Rating.Excellent, Utc(2026, 12, 12, 22)),
        ];
        var alert = a.Check.DecideBest(nights, Harness.London, a.H.Store.Settings, Utc(2026, 12, 10, 16))!;
        Assert.Equal("Best night this week", alert.Title);
        Assert.Equal("Sat 12 Dec · Deep sky: Excellent 22:00–04:00 UTC · London", alert.Body);
        Assert.Equal("best-00000000-0000-0000-0000-000000000001-2026-12-12", alert.NightKey);

        a.H.Store.UpdateSettings(s => s with { NotificationRule = s.NotificationRule with { BestNightOfWeek = false } });
        Assert.Null(a.Check.DecideBest(nights, Harness.London, a.H.Store.Settings, Utc(2026, 12, 10, 16)));
    }

    /// <summary>Test: Alert settings best night is saved.</summary>
    [Fact]
    public void AlertSettings_BestNightIsSaved()
    {
        var h = new Harness();
        var alert = new AlertSettingsViewModel(h.Store, new FakeTaskService(), new SourceStrings());
        Assert.False(alert.BestNightOfWeek);
        alert.BestNightOfWeek = true;
        Assert.True(new AppStore(h.Directory).Settings.NotificationRule.BestNightOfWeek);
    }

    /// <summary>Test: Places bortle caps the shown nights.</summary>
    [Fact]
    public async Task Places_BortleCapsTheShownNights()
    {
        var h = new Harness();
        await h.Nights.LoadAsync();
        var calls = h.Fetcher.Calls;
        var places = new PlacesViewModel(h.Store, new FakeLocation(new LocationFix(LocationStatus.Unavailable)), new SourceStrings(),
            new DisplayContext(CultureInfo.GetCultureInfo("en-GB"), _ => Offset.Zero));
        Assert.Equal(10, places.BortleOptions.Count);
        Assert.Equal("5 · Suburban sky", places.BortleOptions[5].Label);

        places.SetBortle(Harness.London.Id, 9);
        Assert.Equal(9, new AppStore(h.Directory).Saved[0].Bortle);
        Assert.EndsWith(" · Bortle 9", places.Rows.First(r => r.Id == Harness.London.Id).Detail);
        h.Nights.Rebuild();
        Assert.All(h.Nights.Nights.Where(n => n.HasHours), n => Assert.True(n.Night.DeepSky.Rating <= Rating.Poor));
        Assert.Equal(calls, h.Fetcher.Calls);  // rebuilt from the loaded forecast
    }

    /// <summary>Test: Log saves edits and deletes on the pc.</summary>
    [Fact]
    public void Log_SavesEditsAndDeletesOnThePc()
    {
        var h = new Harness();
        var now = 1_800_000_000.0;
        var store = new LogStore(h.Directory, () => now);
        var log = new LogViewModel(store, new SourceStrings(), () => h.Store.Settings,
            new DisplayContext(CultureInfo.GetCultureInfo("en-GB"), _ => Offset.Zero));
        var entry = LogViewModel.Draft(null, Harness.London, now) with
        {
            Seeing = Rating.Good, Transparency = Rating.Fair, ForecastPlanetary = Rating.Good, ForecastDeepSky = Rating.Poor,
            Targets = "M42",
        };
        log.Save(entry);
        var row = Assert.Single(log.Rows);
        Assert.Equal("London", row.Place);
        Assert.Equal("Seeing: Good · Transparency: Fair", row.Seen);
        Assert.Equal("Forecast: Planetary Good · Deep sky Poor", row.Forecast);
        Assert.Equal("M42", row.Targets);
        Assert.Single(new LogStore(h.Directory).Entries);

        log.Delete(entry.Id);
        Assert.Empty(log.Rows);
        Assert.Empty(new LogStore(h.Directory).Entries);
    }
}

/// <summary>Tests for Log accuracy.</summary>
public class LogAccuracyTests
{
    /// <summary>A log entry with these forecast and observed ratings.</summary>
    /// <param name="planetary">The planetary score forecast, or null.</param>
    /// <param name="seeing">The seeing observed, or null.</param>
    /// <param name="deepSky">The deep-sky score forecast, or null.</param>
    /// <param name="transparency">The transparency observed, or null.</param>
    /// <returns>The entry.</returns>
    private static LogEntry E(Rating? planetary = null, Rating? seeing = null, Rating? deepSky = null, Rating? transparency = null) =>
        new(Guid.NewGuid(), 0, "Home", 0, null, planetary, deepSky, seeing, transparency);

    /// <summary>Test: Compares each score with what was seen.</summary>
    [Fact]
    public void ComparesEachScoreWithWhatWasSeen()
    {
        var accuracy = LogAccuracy.Compute([
            E(Rating.Good, Rating.Good, Rating.Excellent, Rating.Fair),
            E(Rating.Excellent, Rating.Fair, Rating.Good, Rating.Fair),
            E(Rating.Fair, Rating.Good),
            E(Rating.Good),
            E(seeing: Rating.Poor),
        ]);
        Assert.Equal([AccuracyKind.Planetary, AccuracyKind.DeepSky], accuracy.Select(a => a.Kind));
        Assert.Equal((3, 1, 2), (accuracy[0].Count, accuracy[0].Exact, accuracy[0].WithinOne));
        Assert.Equal(1.0 / 3, accuracy[0].Bias, 9);
        Assert.Equal((2, 0, 1, 1.5), (accuracy[1].Count, accuracy[1].Exact, accuracy[1].WithinOne, accuracy[1].Bias));
        Assert.Empty(LogAccuracy.Compute([E(Rating.Good), E(transparency: Rating.Bad)]));
    }

    /// <summary>Test: Lines match the apple wording.</summary>
    [Fact]
    public void LinesMatchTheAppleWording()
    {
        var text = new Text(new SourceStrings(), CultureInfo.GetCultureInfo("en-GB"));
        Assert.Equal(["Deep sky vs your transparency", "6 of 9 nights within one step", "The forecast ran high by 0.8 steps on average."],
            LogViewModel.AccuracyLines(new LogAccuracy(AccuracyKind.DeepSky, 9, 3, 6, 0.84), text));
        Assert.Equal("The forecast ran low by 1.5 steps on average.",
            LogViewModel.AccuracyLines(new LogAccuracy(AccuracyKind.Planetary, 4, 1, 2, -1.5), text)[^1]);
        Assert.Equal(2, LogViewModel.AccuracyLines(new LogAccuracy(AccuracyKind.Planetary, 2, 2, 2, 0), text).Count);
    }
}
