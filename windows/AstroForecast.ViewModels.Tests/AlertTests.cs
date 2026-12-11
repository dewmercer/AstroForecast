using System.Globalization;
using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;
using AstroForecast.Core.Notifications;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.ViewModels;
using NodaTime;

namespace AstroForecast.ViewModels.Tests;

internal sealed class FakeTaskService : IScheduledTaskService
{
    public (int Hour, int Minute)? Scheduled;
    public int Removals;

    public bool Schedule(int hour, int minute)
    {
        Scheduled = (hour, minute);
        return true;
    }

    public bool Remove()
    {
        Scheduled = null;
        Removals++;
        return true;
    }
}

/// Takes a moment per call, records the calling thread, and can fail.
internal sealed class SlowTaskService : IScheduledTaskService
{
    public (int Hour, int Minute)? Scheduled;
    public int LastThread;
    public bool Fails;

    public bool Schedule(int hour, int minute)
    {
        Thread.Sleep(20);
        LastThread = Environment.CurrentManagedThreadId;
        if (Fails) return false;
        Scheduled = (hour, minute);
        return true;
    }

    public bool Remove()
    {
        Thread.Sleep(20);
        LastThread = Environment.CurrentManagedThreadId;
        if (Fails) return false;
        Scheduled = null;
        return true;
    }
}

internal sealed class AlertHarness
{
    public readonly Harness H = new();
    public readonly List<EveningAlert> Shown = [];
    public readonly EveningCheck Check;

    public AlertHarness(Rating threshold = Rating.Bad, ScoreKind kind = ScoreKind.Either, int hour = 16, int pcOffsetHours = 0)
    {
        H.Store.UpdateSettings(s => s with
        {
            NotificationRule = new NotificationRule(Enabled: true, PlaceId: Harness.London.Id, ScoreKind: kind, Threshold: threshold, Hour: hour),
        });
        var client = new OpenMeteoClient(H.Fetcher, new ForecastCache(Path.Combine(H.Directory, "cache")), () => H.Now);
        var display = new DisplayContext(CultureInfo.GetCultureInfo("en-GB"), _ => Offset.FromHours(pcOffsetHours));
        Check = new EveningCheck(client, H.Store, new SourceStrings(), display, () => H.Now);
    }

    public Task<EveningAlert?> RunAsync() => Check.RunAsync(alert =>
    {
        Shown.Add(alert);
        return Task.CompletedTask;
    });

    /// Tonight as the check sees it.
    public NightForecast Tonight()
    {
        var bundle = new ForecastCache(Path.Combine(H.Directory, "cache")).Load(Harness.London.Coordinate)!;
        return ForecastBuilder.Build(bundle, Harness.London.Coordinate, H.Now)[0];
    }
}

public class AlertTests
{
    [Fact]
    public async Task EveningCheck_NotifiesWithTheMacWording()
    {
        var a = new AlertHarness();
        var alert = await a.RunAsync();

        Assert.NotNull(alert);
        Assert.Single(a.Shown);
        Assert.Equal("Observing forecast", alert.Title);
        Assert.Matches(@"^(Planetary|Deep sky): (Bad|Poor|Fair|Good|Excellent) \d\d:\d\d–\d\d:\d\d · London$", alert.Body);
        var link = NightLink.Parse(alert.Argument);
        Assert.Equal(Harness.London.Id, link?.PlaceId);
        Assert.Equal(a.Tonight().Window.EveningDate, link?.Date);
    }

    [Fact]
    public async Task EveningCheck_OncePerNight()
    {
        var a = new AlertHarness();
        var first = await a.RunAsync();
        var second = await a.RunAsync();

        Assert.NotNull(first);
        Assert.Null(second);
        Assert.Single(a.Shown);
        Assert.Contains(first.NightKey, a.H.Store.SentNightKeys);
    }

    [Fact]
    public async Task EveningCheck_LateRun_NotifiesOnlyBeforeWindowEnds()
    {
        var a = new AlertHarness();
        await a.RunAsync();  // fills the cache
        var decision = NotificationDecider.Decide(a.Tonight(), Harness.London.Id, a.H.Store.Settings.NotificationRule, new HashSet<string>())!.Value;
        a.H.Store.ClearSentNightKeys();
        a.Shown.Clear();

        // The PC was off at 16:00 and the task runs late (here after midnight: tonight's best window is before
        // dawn), before the window has ended: it notifies. (Run late enough to leave less than 2 h of window and
        // the decider itself finds none, as on the iPhone.)
        var alertTime = FixtureFetcher.FirstHour + 16 * 3600;
        a.H.Now = decision.Window.Start - 60;
        Assert.True(a.H.Now > alertTime);
        Assert.NotNull(await a.RunAsync());

        // After the window has ended: nothing.
        a.H.Store.ClearSentNightKeys();
        a.H.Now = decision.Window.End + 60;
        var late = await a.RunAsync();
        Assert.True(late is null || late.NightKey != decision.NightKey);
    }

    [Theory]
    [InlineData(-10, 23)]  // a PC in Hawaii, 10 h behind London, alerting at 23:00: London's night has moved on
    [InlineData(-8, 21)]
    [InlineData(9, 16)]    // a PC in Tokyo, ahead of London
    public async Task EveningCheck_AlertsAtTheSetTimeWhateverThePcZone(int pcOffsetHours, int hour)
    {
        var a = new AlertHarness(hour: hour, pcOffsetHours: pcOffsetHours);
        // The task fires at the set time on the PC's clock, on the fixture's second day.
        a.H.Now = FixtureFetcher.FirstHour + 86400 + (hour - pcOffsetHours) * 3600;
        var bundle = await new OpenMeteoClient(a.H.Fetcher, new ForecastCache(Path.Combine(a.H.Directory, "probe")), () => a.H.Now)
            .ForecastAsync(Harness.London.Coordinate, false, CancellationToken.None);
        var tonight = ForecastBuilder.Build(bundle.Bundle, Harness.London.Coordinate, a.H.Now)[0];
        var decision = NotificationDecider.Decide(tonight, Harness.London.Id, a.H.Store.Settings.NotificationRule, new HashSet<string>());
        Assert.NotNull(decision);  // the scenario has a window to alert on, as the iPhone would

        Assert.NotNull(await a.RunAsync());
    }

    [Theory]
    [InlineData(0, null)]
    [InlineData(9, " GMT · London")]   // a PC in Tokyo: London's times are labelled, as on the iPhone
    public async Task EveningCheck_LabelsTimesInAnotherZoneByOffset(int pcOffsetHours, string? suffix)
    {
        var a = new AlertHarness(pcOffsetHours: pcOffsetHours);
        var alert = await a.RunAsync();
        Assert.NotNull(alert);
        Assert.DoesNotContain("Europe/", alert!.Body);
        if (suffix is null) Assert.DoesNotContain("GMT", alert.Body);
        else Assert.EndsWith(suffix, alert.Body);
    }

    [Theory]
    [InlineData("Asia/Tokyo", "GMT+9")]
    [InlineData("Asia/Kolkata", "GMT+5:30")]
    [InlineData("America/Sao_Paulo", "GMT-3")]
    [InlineData("Europe/London", "GMT")]
    public void ZoneLabel_IsTheGmtOffset(string zone, string label)
    {
        var winter = NodaTime.Instant.FromUtc(2026, 12, 10, 12, 0);
        Assert.Equal(label, Formats.ZoneLabel(NodaTime.DateTimeZoneProviders.Tzdb[zone], winter));
    }

    [Fact]
    public async Task AlertSettings_SchedulesOffTheCallerInOrderAndReportsFailures()
    {
        var h = new Harness();
        var tasks = new SlowTaskService();
        var alert = new AlertSettingsViewModel(h.Store, tasks, new SourceStrings());
        alert.Enabled = true;
        alert.Enabled = false;
        alert.Enabled = true;          // a quick toggle: the last state wins
        await alert.WhenScheduled();
        Assert.Equal((16, 0), tasks.Scheduled);
        Assert.NotEqual(Environment.CurrentManagedThreadId, tasks.LastThread);
        Assert.Null(alert.SchedulingError);

        tasks.Fails = true;
        alert.Time = new TimeSpan(20, 0, 0);
        await alert.WhenScheduled();
        Assert.Equal("Couldn’t set up the evening alert in Task Scheduler. Try again, or check that Task Scheduler is running.",
            alert.SchedulingError);
        tasks.Fails = false;
        alert.Sync();
        await alert.WhenScheduled();
        Assert.Null(alert.SchedulingError);
    }

    [Fact]
    public void SentNightKeys_SurviveAnotherProcessWritingSettings()
    {
        // The headless check (one AppStore) records the night while the open app (another) changes a setting.
        var h = new Harness();
        var check = new AppStore(h.Directory);
        check.RecordSent("night-1");
        h.Store.UpdateSettings(s => s with { TimeDisplay = TimeDisplay.Utc });

        Assert.Contains("night-1", new AppStore(h.Directory).SentNightKeys);
        Assert.Contains("night-1", h.Store.SentNightKeys);
        Assert.Equal(TimeDisplay.Utc, new AppStore(h.Directory).Settings.TimeDisplay);
    }

    [Fact]
    public async Task EveningCheck_BelowThreshold_NoNotification()
    {
        var probe = new AlertHarness();
        await probe.RunAsync();
        var tonight = probe.Tonight();
        var best = (Rating)Math.Max((int)tonight.Planetary.Rating, (int)tonight.DeepSky.Rating);
        Assert.True(best < Rating.Excellent, "the fixture's tonight must score below Excellent");

        var a = new AlertHarness(threshold: best.Shifted(1));
        Assert.Null(await a.RunAsync());
        Assert.Empty(a.Shown);
        Assert.Empty(a.H.Store.SentNightKeys);
    }

    [Fact]
    public async Task EveningCheck_SkipsWhenOfflineOrDisabled()
    {
        var a = new AlertHarness();
        a.H.Fetcher.Offline = true;
        Assert.Null(await a.RunAsync());

        var b = new AlertHarness();
        b.H.Store.UpdateSettings(s => s with { NotificationRule = s.NotificationRule with { Enabled = false } });
        Assert.Null(await b.RunAsync());
        Assert.Equal(0, b.H.Fetcher.Calls);
    }

    [Fact]
    public async Task EveningCheck_UsesTheCurrentLocationWhenNoPlaceIsChosen()
    {
        var a = new AlertHarness();
        a.H.Store.DeletePlace(Harness.London.Id);
        a.H.Store.UpdateCurrentLocation(Harness.London.Coordinate, "Current location");
        a.H.Store.UpdateSettings(s => s with { NotificationRule = s.NotificationRule with { PlaceId = null } });

        var alert = await a.RunAsync();
        Assert.EndsWith(" · Current location", alert?.Body);
        Assert.Equal(a.H.Store.Current!.Id, NightLink.Parse(alert!.Argument)?.PlaceId);
    }

    [Fact]
    public async Task AlertSettings_TogglesScheduledTask()
    {
        var h = new Harness();
        var tasks = new FakeTaskService();
        var alert = new AlertSettingsViewModel(h.Store, tasks, new SourceStrings());

        alert.Enabled = true;
        await alert.WhenScheduled();
        Assert.Equal((16, 0), tasks.Scheduled);

        alert.Time = new TimeSpan(21, 30, 0);
        await alert.WhenScheduled();
        Assert.Equal((21, 30), tasks.Scheduled);
        Assert.Equal(21, h.Store.Settings.NotificationRule.Hour);
        Assert.Equal(30, h.Store.Settings.NotificationRule.Minute);

        alert.Threshold = Rating.Excellent;
        alert.ScoreKind = ScoreKind.DeepSky;
        alert.PlaceId = Harness.London.Id;
        Assert.Equal(new NotificationRule(true, Harness.London.Id, ScoreKind.DeepSky, Rating.Excellent, 21, 30), h.Store.Settings.NotificationRule);

        alert.Enabled = false;
        await alert.WhenScheduled();
        Assert.Null(tasks.Scheduled);
        Assert.Equal(1, tasks.Removals);

        // Startup re-registers the task when the alert is on (the app may have moved), and removes a stale one when off.
        var fresh = new FakeTaskService { Scheduled = (9, 0) };
        var startup = new AlertSettingsViewModel(h.Store, fresh, new SourceStrings());
        startup.Sync();
        await startup.WhenScheduled();
        Assert.Null(fresh.Scheduled);
        h.Store.UpdateSettings(s => s with { NotificationRule = s.NotificationRule with { Enabled = true } });
        startup = new AlertSettingsViewModel(h.Store, fresh, new SourceStrings());
        startup.Sync();
        await startup.WhenScheduled();
        Assert.Equal((21, 30), fresh.Scheduled);
    }

    [Fact]
    public void AlertSettings_ListsPlacesKindsAndRatings()
    {
        var h = new Harness();
        var alert = new AlertSettingsViewModel(h.Store, new FakeTaskService(), new SourceStrings());
        Assert.Equal(["Current location", "London"], alert.PlaceOptions.Select(o => o.Label));
        Assert.Null(alert.PlaceOptions[0].Value);
        Assert.Equal(["Planetary", "Deep sky", "Either"], alert.KindOptions.Select(o => o.Label));
        Assert.Equal(["Excellent", "Good", "Fair", "Poor", "Bad"], alert.ThresholdOptions.Select(o => o.Label));
    }

    [Fact]
    public async Task NotificationActivation_OpensPlaceAndNight()
    {
        var paris = new Place(Guid.NewGuid(), "Paris", Coordinate.Create(48.86, 2.35)!.Value);
        var h = new Harness();
        h.Store.AddPlace(paris);
        await h.Nights.LoadAsync();
        var second = h.Nights.Nights[1].Night.Window.EveningDate;

        var argument = NightLink.Format(Harness.London.Id, second);
        Assert.Equal($"astroforecast://night?place={Harness.London.Id}&date={second:yyyy-MM-dd}", argument);
        var link = NightLink.Parse(argument);
        Assert.NotNull(link);

        h.Store.SelectedPlaceId = paris.Id;
        await h.Nights.OpenNightAsync(link.Value.PlaceId, link.Value.Date);
        Assert.Equal(Harness.London.Id, h.Store.SelectedPlace?.Id);
        Assert.Equal(second, h.Nights.SelectedNight?.Night.Window.EveningDate);

        Assert.Null(NightLink.Parse(null));
        Assert.Null(NightLink.Parse("astroforecast://night?place=nope&date=2026-12-10"));
        Assert.Null(NightLink.Parse("https://example.com/night?place=" + Guid.NewGuid() + "&date=2026-12-10"));
        Assert.Null(NightLink.Parse("astroforecast://night?place=" + Guid.NewGuid() + "&date=10/12/2026"));
    }
}

public class EveningTaskXmlTests
{
    [Fact]
    public void EveningTask_RunsDailyAtTheSetTimeAndCatchesUp()
    {
        var xml = EveningTaskXml.Build(21, 5, @"C:\Users\A & B\AstroForecast\AstroForecast.exe", @"PC\A & B", new NodaTime.LocalDate(2026, 12, 10));
        var doc = System.Xml.Linq.XDocument.Parse(xml);
        System.Xml.Linq.XNamespace ns = "http://schemas.microsoft.com/windows/2004/02/mit/task";
        var trigger = doc.Descendants(ns + "CalendarTrigger").Single();
        Assert.Equal("2026-12-10T21:05:00", trigger.Element(ns + "StartBoundary")?.Value);
        Assert.Equal("1", trigger.Descendants(ns + "DaysInterval").Single().Value);
        Assert.Equal("true", doc.Descendants(ns + "StartWhenAvailable").Single().Value);
        Assert.Equal("false", doc.Descendants(ns + "DisallowStartIfOnBatteries").Single().Value);
        Assert.Equal("InteractiveToken", doc.Descendants(ns + "LogonType").Single().Value);
        Assert.Equal(@"PC\A & B", doc.Descendants(ns + "UserId").Single().Value);
        Assert.Equal(@"C:\Users\A & B\AstroForecast\AstroForecast.exe", doc.Descendants(ns + "Command").Single().Value);
        Assert.Equal("--evening-check", doc.Descendants(ns + "Arguments").Single().Value);
        Assert.Equal("Astro Forecast Evening Check", EveningTaskXml.TaskName);
        // The name before the rename, removed when the alert is set up again so no copy keeps running.
        Assert.Equal("AstroForecast Evening Check", EveningTaskXml.LegacyTaskName);
        Assert.Contains("Astro Forecast evening alert", doc.Descendants(ns + "Description").Single().Value);
    }
}
