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
public class NewFeatureTests
{
    private static double Utc(int year, int month, int day, int hour = 0) =>
        new LocalDateTime(year, month, day, hour, 0).InUtc().ToInstant().ToUnixTimeSeconds();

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
    }

    private static NightForecast Night(LocalDate evening, Rating deepSky, double windowStart)
    {
        var start = evening.AtMidnight().InUtc().ToInstant().ToUnixTimeSeconds() + 12 * 3600;
        var window = new NightWindow(evening, start, start + 86_400, DateTimeZone.Utc, Darkness.Astronomical, null, []);
        return new NightForecast(window, [], new NightScore(Rating.Bad, null, LimitingFactor.None),
            new NightScore(deepSky, new Interval(windowStart, windowStart + 6 * 3600), LimitingFactor.None),
            Confidence.Normal, Confidence.Normal, 0, new MoonNight(false, [], null));
    }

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

    [Fact]
    public void AlertSettings_BestNightIsSaved()
    {
        var h = new Harness();
        var alert = new AlertSettingsViewModel(h.Store, new FakeTaskService(), new SourceStrings());
        Assert.False(alert.BestNightOfWeek);
        alert.BestNightOfWeek = true;
        Assert.True(new AppStore(h.Directory).Settings.NotificationRule.BestNightOfWeek);
    }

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
