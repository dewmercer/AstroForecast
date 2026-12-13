using System.Globalization;
using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;
using AstroForecast.Core.Notifications;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.Core.Seeing;
using CommunityToolkit.Mvvm.ComponentModel;
using NodaTime;
using NodaTime.Text;

namespace AstroForecast.ViewModels;

/// The per-user Task Scheduler task that runs `AstroForecast.exe --evening-check` daily.
public interface IScheduledTaskService
{
    /// Creates or replaces the daily task at this local time; false when it failed.
    bool Schedule(int hour, int minute);

    /// Deletes the task (nothing happens when there is none); false when it failed.
    bool Remove();
}

/// A notification to show: its text, and the night link it opens.
public sealed record EveningAlert(string Title, string Body, string Argument, string NightKey);

/// `astroforecast://night?place=<id>&date=<yyyy-MM-dd>`: the Apple widgets' deep link, used as the notification's
/// activation argument.
public static class NightLink
{
    public static string Format(Guid placeId, LocalDate date) =>
        $"astroforecast://night?place={placeId:D}&date={LocalDatePattern.Iso.Format(date)}";

    public static (Guid PlaceId, LocalDate Date)? Parse(string? argument)
    {
        if (!Uri.TryCreate(argument, UriKind.Absolute, out var uri) || uri.Scheme != "astroforecast" || uri.Host != "night")
            return null;
        string? place = null, date = null;
        foreach (var pair in uri.Query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var parts = pair.Split('=', 2);
            var value = parts.Length == 2 ? Uri.UnescapeDataString(parts[1]) : "";
            if (parts[0] == "place") place = value;
            else if (parts[0] == "date") date = value;
        }
        if (!Guid.TryParse(place, out var id)) return null;
        var parsed = LocalDatePattern.Iso.Parse(date ?? "");
        return parsed.Success ? (id, parsed.Value) : null;
    }
}

/// The headless evening check (`--evening-check`), as the iPhone's `BackgroundRefresh.check`: the alert's place
/// (none chosen = the current location), tonight, `NotificationDecider`, then one notification per night.
public sealed class EveningCheck(OpenMeteoClient client, AppStore store, IStrings strings, DisplayContext? display = null, Func<double>? now = null)
{
    private readonly DisplayContext _display = display ?? DisplayContext.Current;
    private readonly Func<double> _now = now ?? (() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0);

    /// Fetches (through the cache), decides, shows and records tonight's alert and, when the rule asks, the week's best
    /// night. Returns the first alert shown, or null.
    public async Task<EveningAlert?> RunAsync(Func<EveningAlert, Task> show, CancellationToken cancellationToken = default)
    {
        var settings = store.Settings;
        var rule = settings.NotificationRule;
        if (!rule.Enabled) return null;
        var place = (rule.PlaceId is { } id ? store.Saved.FirstOrDefault(p => p.Id == id) : null) ?? store.Current;
        if (place is null) return null;

        ForecastResult result;
        try
        {
            result = await client.ForecastAsync(place.Coordinate, settings.WeatherModel, false, cancellationToken);
        }
        catch (OpenMeteoException)
        {
            return null;
        }
        // A saved copy after a failed fetch isn't fresh enough to alert on (the iPhone skips too).
        if (result.ServedFromCacheAfterError) return null;
        // The settings changed while fetching: the next run uses the new ones.
        if (store.Settings.NotificationRule != rule || store.Settings.IgnoreMoonForDeepSky != settings.IgnoreMoonForDeepSky
            || !Equals(store.Settings.NightRating, settings.NightRating)
            || store.Settings.WeatherModel != settings.WeatherModel) return null;

        var time = _now();
        var nights = ForecastBuilder.Build(result.Bundle, place.Coordinate, time, options: new ScoringOptions(settings.IgnoreMoonForDeepSky, place.Bortle, settings.NightRating));
        if (nights.Count == 0) return null;
        EveningAlert? first = null;
        foreach (var alert in new[] { Decide(nights[0], place, settings, time), DecideBest(nights, place, settings, time) })
        {
            if (alert is null) continue;
            await show(alert);
            store.RecordSent(alert.NightKey);
            first ??= alert;
        }
        return first;
    }

    /// The week's best night, when the rule asks for it and it beats tonight (see `NotificationDecider.BestNight`):
    /// "Best night this week", "Sat 12 Dec · Deep sky: Excellent 22:00–04:00 · Home".
    public EveningAlert? DecideBest(IReadOnlyList<NightForecast> nights, Place place, AppSettings settings, double now)
    {
        if (NotificationDecider.BestNight(nights, place.Id, settings.NotificationRule, store.SentNightKeys.ToHashSet())
            is not { } decision) return null;
        if (decision.Window.End <= now) return null;
        var night = nights.First(n => n.Window.EveningDate == decision.EveningDate);
        var text = new Text(strings, _display.Culture);
        var formats = new Formats(text, _display, settings.Clock);
        var body = formats.Day(decision.EveningDate) + " · " + Body(decision, night, place, settings, text, formats);
        return new EveningAlert(text["Best night this week"], body, NightLink.Format(place.Id, decision.EveningDate), decision.NightKey);
    }

    /// The alert for tonight, or null: below the threshold, already sent, too short a window, or a window that has
    /// already ended.
    public EveningAlert? Decide(NightForecast tonight, Place place, AppSettings settings, double now)
    {
        var rule = settings.NotificationRule;
        if (NotificationDecider.Decide(tonight, place.Id, rule, store.SentNightKeys.ToHashSet()) is not { } decision) return null;
        // The task only starts at or after the alert time (late when the PC was off), and notifies at once: the
        // window just must not have ended.
        if (decision.Window.End <= now) return null;

        var text = new Text(strings, _display.Culture);
        var formats = new Formats(text, _display, settings.Clock);
        return new EveningAlert(text["Observing forecast"], Body(decision, tonight, place, settings, text, formats),
            NightLink.Format(place.Id, tonight.Window.EveningDate), decision.NightKey);
    }

    /// "Planetary: Good 01:00–04:00 · Home", the times labelled when not in the PC's zone.
    private string Body(NotificationDecision decision, NightForecast tonight, Place place, AppSettings settings, Text text, Formats formats)
    {
        var scores = new ScoreText(text, formats);
        var zone = Formats.DisplayZone(tonight.Window.TimeZone, settings.TimeDisplay);
        var window = formats.Range(decision.Window, zone);
        if (zone == DateTimeZone.Utc) window += " UTC";
        else if (zone.GetUtcOffset(Core.Astronomy.NightCalendar.ToInstant(decision.Window.Start)) != _display.DeviceOffset(Core.Astronomy.NightCalendar.ToInstant(decision.Window.Start)))
            window += " " + Formats.ZoneLabel(zone, Core.Astronomy.NightCalendar.ToInstant(decision.Window.Start));
        var kind = scores.KindName(decision.Kind == ScoreKind.DeepSky ? NightScoreKind.DeepSky : NightScoreKind.Planetary);
        return text.T("%@: %@ %@ · %@", kind, scores.RatingLabel(decision.Rating), window, place.Name);
    }
}

/// The evening alert's settings: on/off, place, score, threshold and time. Turning it on, or changing the time,
/// (re)creates the scheduled task; turning it off deletes it. schtasks.exe is slow, so the task is updated on a
/// background thread, one change at a time, each making the task match the settings as they are by then.
public sealed class AlertSettingsViewModel : ObservableObject
{
    private readonly AppStore _store;
    private readonly IScheduledTaskService _tasks;
    private readonly IStrings _strings;
    private readonly DisplayContext _display;
    /// Where `SchedulingError` changes are raised: the UI thread that created the view model.
    private readonly SynchronizationContext? _context = SynchronizationContext.Current;
    private readonly object _gate = new();
    private Task _queue = Task.CompletedTask;
    private string? _schedulingError;

    public AlertSettingsViewModel(AppStore store, IScheduledTaskService tasks, IStrings strings, DisplayContext? display = null)
    {
        _store = store;
        _tasks = tasks;
        _strings = strings;
        _display = display ?? DisplayContext.Current;
        var text = new Text(strings, _display.Culture);
        var scores = new ScoreText(text, new Formats(text, _display));
        KindOptions =
        [
            new(scores.KindName(NightScoreKind.Planetary), ScoreKind.Planetary),
            new(scores.KindName(NightScoreKind.DeepSky), ScoreKind.DeepSky),
            new(strings["Either"], ScoreKind.Either),
        ];
        ThresholdOptions = [.. new[] { Rating.Excellent, Rating.Good, Rating.Fair, Rating.Poor, Rating.Bad }.Select(r => new Option<Rating>(scores.RatingLabel(r), r))];
        _store.Changed += (_, _) => OnPropertyChanged(string.Empty);
    }

    public IReadOnlyList<Option<ScoreKind>> KindOptions { get; }
    public IReadOnlyList<Option<Rating>> ThresholdOptions { get; }

    /// "Current location" (null), then the saved places.
    public IReadOnlyList<Option<Guid>> PlaceOptions =>
        [new(_strings["Current location"], null), .. _store.Saved.Select(p => new Option<Guid>(p.Name, p.Id))];

    private NotificationRule Rule => _store.Settings.NotificationRule;

    public bool Enabled
    {
        get => Rule.Enabled;
        set => Change(r => r with { Enabled = value }, reschedule: true);
    }

    public Guid? PlaceId
    {
        get => Rule.PlaceId;
        set => Change(r => r with { PlaceId = value }, reschedule: false);
    }

    public ScoreKind ScoreKind
    {
        get => Rule.ScoreKind;
        set => Change(r => r with { ScoreKind = value }, reschedule: false);
    }

    public Rating Threshold
    {
        get => Rule.Threshold;
        set => Change(r => r with { Threshold = value }, reschedule: false);
    }

    /// Also announce the coming week's best night.
    public bool BestNightOfWeek
    {
        get => Rule.BestNightOfWeek;
        set => Change(r => r with { BestNightOfWeek = value }, reschedule: false);
    }

    public TimeSpan Time
    {
        get => new(Rule.Hour, Rule.Minute, 0);
        set => Change(r => r with { Hour = Math.Clamp(value.Hours, 0, 23), Minute = Math.Clamp(value.Minutes, 0, 59) }, reschedule: true);
    }

    /// Why the last change to the scheduled task failed, or null.
    public string? SchedulingError { get => _schedulingError; private set => SetProperty(ref _schedulingError, value); }

    /// Makes the scheduled task match the settings, e.g. at startup, in the background (see `WhenScheduled`).
    public void Sync()
    {
        lock (_gate) _queue = _queue.ContinueWith(_ => Apply(), TaskScheduler.Default).Unwrap();
    }

    /// Completes when every queued change to the task has been made.
    public Task WhenScheduled()
    {
        lock (_gate) return _queue;
    }

    private Task Apply()
    {
        var rule = Rule;
        bool succeeded;
        try
        {
            succeeded = rule.Enabled ? _tasks.Schedule(rule.Hour, rule.Minute) : _tasks.Remove();
        }
        catch (Exception)
        {
            succeeded = false;
        }
        var error = succeeded ? null
            : _strings["Couldn’t set up the evening alert in Task Scheduler. Try again, or check that Task Scheduler is running."];
        if (_context is null)
        {
            SchedulingError = error;
            return Task.CompletedTask;
        }
        var done = new TaskCompletionSource();
        _context.Post(_ =>
        {
            SchedulingError = error;
            done.SetResult();
        }, null);
        return done.Task;
    }

    private void Change(Func<NotificationRule, NotificationRule> change, bool reschedule)
    {
        var before = Rule;
        _store.UpdateSettings(s => s with { NotificationRule = change(s.NotificationRule) });
        if (reschedule && Rule != before) Sync();
    }
}

/// The Task Scheduler definition for the evening check: daily at the alert time on the PC's clock, run as soon as
/// possible after a missed start, as the signed-in user, on battery too, for at most 10 minutes.
public static class EveningTaskXml
{
    public const string TaskName = "Astro Forecast Evening Check";
    /// The task's name before the app was renamed "Astro Forecast"; deleted whenever the task is set up or removed.
    public const string LegacyTaskName = "AstroForecast Evening Check";

    public static string Build(int hour, int minute, string executable, string user, LocalDate today)
    {
        System.Xml.Linq.XNamespace ns = "http://schemas.microsoft.com/windows/2004/02/mit/task";
        System.Xml.Linq.XElement E(string name, params object[] content) => new(ns + name, content);
        var start = today.At(new LocalTime(hour, minute)).ToString("yyyy-MM-dd'T'HH:mm:ss", CultureInfo.InvariantCulture);
        var task = E("Task", new System.Xml.Linq.XAttribute("version", "1.2"),
            E("RegistrationInfo", E("Description", "Checks tonight's observing forecast and shows the Astro Forecast evening alert.")),
            E("Triggers", E("CalendarTrigger", E("StartBoundary", start), E("Enabled", "true"), E("ScheduleByDay", E("DaysInterval", "1")))),
            E("Principals", E("Principal", new System.Xml.Linq.XAttribute("id", "Author"),
                E("UserId", user), E("LogonType", "InteractiveToken"), E("RunLevel", "LeastPrivilege"))),
            E("Settings",
                E("MultipleInstancesPolicy", "IgnoreNew"),
                E("DisallowStartIfOnBatteries", "false"),
                E("StopIfGoingOnBatteries", "false"),
                E("StartWhenAvailable", "true"),
                E("RunOnlyIfNetworkAvailable", "false"),
                E("AllowStartOnDemand", "true"),
                E("Enabled", "true"),
                E("Hidden", "false"),
                E("ExecutionTimeLimit", "PT10M"),
                E("Priority", "7")),
            E("Actions", new System.Xml.Linq.XAttribute("Context", "Author"),
                E("Exec", E("Command", executable), E("Arguments", "--evening-check"))));
        return new System.Xml.Linq.XDocument(new System.Xml.Linq.XDeclaration("1.0", "UTF-16", null), task).Declaration + "\n" + task;
    }
}
