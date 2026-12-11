using AstroForecast.Core.Forecast;
using AstroForecast.Core.Log;
using AstroForecast.Core.Models;
using CommunityToolkit.Mvvm.ComponentModel;

namespace AstroForecast.ViewModels;

/// The observing log, kept on this PC in `observing-log.json` beside the places and settings. (The Apple apps sync
/// theirs through iCloud; the file format is theirs, so it could be shared later.)
public sealed class LogStore
{
    private readonly string _path;
    private readonly Func<double> _now;
    private IReadOnlyList<LogEntry> _entries;

    public LogStore(string directory, Func<double>? now = null)
    {
        _path = Path.Combine(directory, "observing-log.json");
        _now = now ?? (() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0);
        _entries = File.Exists(_path) ? ObservingLog.Decode(File.ReadAllText(_path)) ?? [] : [];
        _entries = ObservingLog.Sorted(_entries);
    }

    public event EventHandler? Changed;

    /// Newest observation first.
    public IReadOnlyList<LogEntry> Entries => _entries;

    /// Adds or replaces an entry, stamped with the time of the edit.
    public void Save(LogEntry entry)
    {
        _entries = ObservingLog.Sorted(_entries.Where(e => e.Id != entry.Id).Append(entry with { Modified = _now() }));
        Persist();
    }

    public void Delete(Guid id)
    {
        _entries = _entries.Where(e => e.Id != id).ToList();
        Persist();
    }

    private void Persist()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(_path)!);
        var temporary = _path + ".tmp";
        File.WriteAllText(temporary, ObservingLog.Encode(_entries));
        File.Move(temporary, _path, overwrite: true);
        Changed?.Invoke(this, EventArgs.Empty);
    }
}

/// A log entry in the list: when and where, the sky as seen and as forecast, and the targets.
public sealed record LogRowViewModel(Guid Id, string Date, string Place, string? Seen, string? Forecast, string? Targets);

/// The log screen: rows, a draft for the night on screen, and the rating choices for the editor.
public sealed class LogViewModel : ObservableObject
{
    private readonly LogStore _log;
    private readonly IStrings _strings;
    private readonly DisplayContext _display;
    private readonly Func<AppSettings> _settings;

    public LogViewModel(LogStore log, IStrings strings, Func<AppSettings> settings, DisplayContext? display = null)
    {
        _log = log;
        _strings = strings;
        _settings = settings;
        _display = display ?? DisplayContext.Current;
        _log.Changed += (_, _) =>
        {
            OnPropertyChanged(nameof(Rows));
            OnPropertyChanged(nameof(Accuracy));
        };
        var text = new Text(strings, _display.Culture);
        var scores = new ScoreText(text, new Formats(text, _display));
        RatingOptions =
            [new(strings["Not rated"], null), .. new[] { Rating.Excellent, Rating.Good, Rating.Fair, Rating.Poor, Rating.Bad }
                .Select(r => new Option<Rating>(scores.RatingLabel(r), r))];
    }

    public IReadOnlyList<Option<Rating>> RatingOptions { get; }

    public IReadOnlyList<LogRowViewModel> Rows
    {
        get
        {
            var text = new Text(_strings, _display.Culture);
            var formats = new Formats(text, _display, _settings().Clock);
            return _log.Entries.Select(e => new LogRowViewModel(e.Id, Date(e.Date, formats), e.PlaceName, Seen(e, text),
                Forecast(e, text), e.Targets.Length > 0 ? e.Targets : null)).ToList();
        }
    }

    /// "Forecast vs what you saw": per score, its title, "6 of 9 nights within one step" and, when the forecast
    /// leans one way, how far.
    public string AccuracyHeading => _strings["Forecast vs what you saw"];

    public IReadOnlyList<IReadOnlyList<string>> Accuracy
    {
        get
        {
            var text = new Text(_strings, _display.Culture);
            return LogAccuracy.Compute(_log.Entries).Select(a => AccuracyLines(a, text)).ToList();
        }
    }

    public static IReadOnlyList<string> AccuracyLines(LogAccuracy accuracy, Text text)
    {
        var lines = new List<string>
        {
            accuracy.Kind == AccuracyKind.Planetary ? text["Planetary vs your seeing"] : text["Deep sky vs your transparency"],
            text.T("%lld of %lld nights within one step", accuracy.WithinOne, accuracy.Count),
        };
        var steps = Math.Abs(accuracy.Bias).ToString("0.0", text.Culture);
        if (accuracy.RunsHigh) lines.Add(text.T("The forecast ran high by %@ steps on average.", steps));
        else if (accuracy.RunsLow) lines.Add(text.T("The forecast ran low by %@ steps on average.", steps));
        return lines;
    }

    public LogEntry? Entry(Guid id) => _log.Entries.FirstOrDefault(e => e.Id == id);
    public void Save(LogEntry entry) => _log.Save(entry);
    public void Delete(Guid id) => _log.Delete(id);

    /// A new entry for the night on screen: at the start of its dark hours (else now), at its place, with its forecast.
    public static LogEntry Draft(NightForecast? night, Place? place, double now)
    {
        var start = night?.Window.DarkInterval?.Start ?? (night?.Window.DarkHours.Count > 0 ? night.Window.DarkHours[0] : now);
        var hasHours = night is { Hours.Count: > 0 };
        return new LogEntry(Guid.NewGuid(), start, place?.Name ?? "", now, place?.Id,
            hasHours ? night!.Planetary.Rating : null, hasHours ? night!.DeepSky.Rating : null);
    }

    /// e.g. "Thu 10 Dec 18:05", on the PC's clock.
    private string Date(double time, Formats formats)
    {
        var instant = NodaTime.Instant.FromUnixTimeMilliseconds((long)(time * 1000));
        var zone = NodaTime.DateTimeZone.ForOffset(_display.DeviceOffset(instant));
        return formats.DateTime(time, zone);
    }

    private static string? Seen(LogEntry entry, Text text)
    {
        var scores = new ScoreText(text, new Formats(text, DisplayContext.Current));
        var parts = new List<string>();
        if (entry.Seeing is { } seeing) parts.Add(text.T("Seeing: %@", scores.RatingLabel(seeing)));
        if (entry.Transparency is { } transparency) parts.Add(text.T("Transparency: %@", scores.RatingLabel(transparency)));
        return parts.Count == 0 ? null : string.Join(" · ", parts);
    }

    private static string? Forecast(LogEntry entry, Text text)
    {
        if (entry.ForecastPlanetary is not { } planetary || entry.ForecastDeepSky is not { } deepSky) return null;
        var scores = new ScoreText(text, new Formats(text, DisplayContext.Current));
        return text.T("Forecast: Planetary %@ · Deep sky %@", scores.RatingLabel(planetary), scores.RatingLabel(deepSky));
    }
}
