// windows/AstroForecast.ViewModels/LogViewModel.cs
//
// Purpose:
//   The observing log's file store and the log screen's view model.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Forecast;
using AstroForecast.Core.Log;
using AstroForecast.Core.Models;
using CommunityToolkit.Mvvm.ComponentModel;

namespace AstroForecast.ViewModels;

/// <summary>
/// The observing log, kept on this PC in <c>observing-log.json</c> beside the places and settings. (The Apple apps sync
/// theirs through iCloud; the file format is theirs, so it could be shared later.)
/// </summary>
public sealed class LogStore
{
    /// <summary>The log file's path.</summary>
    private readonly string _path;
    /// <summary>The current time, Unix seconds (replaceable in tests).</summary>
    private readonly Func<double> _now;
    /// <summary>The entries, newest first.</summary>
    private IReadOnlyList<LogEntry> _entries;

    /// <summary>Opens the log, reading the file when there is one; a file that can't be decoded starts empty.</summary>
    /// <param name="directory">The folder holding observing-log.json.</param>
    /// <param name="now">The current time.</param>
    /// <exception cref="IOException">The log file exists but can't be read.</exception>
    /// <exception cref="UnauthorizedAccessException">The log file can't be opened.</exception>
    public LogStore(string directory, Func<double>? now = null)
    {
        _path = Path.Combine(directory, "observing-log.json");
        _now = now ?? (() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0);
        _entries = File.Exists(_path) ? ObservingLog.Decode(File.ReadAllText(_path)) ?? [] : [];
        _entries = ObservingLog.Sorted(_entries);
    }

    /// <summary>Raised after any change to the log.</summary>
    public event EventHandler? Changed;

    /// <summary>Newest observation first.</summary>
    public IReadOnlyList<LogEntry> Entries => _entries;

    /// <summary>Adds or replaces an entry, stamped with the time of the edit.</summary>
    /// <param name="entry">The entry.</param>
    /// <exception cref="IOException">The log can't be written.</exception>
    /// <exception cref="UnauthorizedAccessException">The log's folder or file can't be written.</exception>
    public void Save(LogEntry entry)
    {
        _entries = ObservingLog.Sorted(_entries.Where(e => e.Id != entry.Id).Append(entry with { Modified = _now() }));
        Persist();
    }

    /// <summary>Deletes an entry; an unknown id does nothing.</summary>
    /// <param name="id">The entry's id.</param>
    /// <exception cref="IOException">The log can't be written.</exception>
    /// <exception cref="UnauthorizedAccessException">The log's folder or file can't be written.</exception>
    public void Delete(Guid id)
    {
        _entries = _entries.Where(e => e.Id != id).ToList();
        Persist();
    }

    /// <summary>Writes the log through a temporary file, then raises <c>Changed</c>.</summary>
    /// <exception cref="IOException">The log can't be written.</exception>
    /// <exception cref="UnauthorizedAccessException">The log's folder or file can't be written.</exception>
    private void Persist()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(_path)!);
        var temporary = _path + ".tmp";
        File.WriteAllText(temporary, ObservingLog.Encode(_entries));
        File.Move(temporary, _path, overwrite: true);
        Changed?.Invoke(this, EventArgs.Empty);
    }
}

/// <summary>A log entry in the list: when and where, the sky as seen and as forecast, and the targets.</summary>
/// <param name="Id">The entry's id.</param>
/// <param name="Date">When it was observed, as text.</param>
/// <param name="Place">The place's name.</param>
/// <param name="Seen">The seeing and transparency as seen, or null.</param>
/// <param name="Forecast">The forecast's ratings, or null.</param>
/// <param name="Targets">What was observed.</param>
public sealed record LogRowViewModel(Guid Id, string Date, string Place, string? Seen, string? Forecast, string? Targets);

/// <summary>The log screen: rows, a draft for the night on screen, and the rating choices for the editor.</summary>
public sealed class LogViewModel : ObservableObject
{
    /// <summary>The observing log.</summary>
    private readonly LogStore _log;
    /// <summary>The text lookup.</summary>
    private readonly IStrings _strings;
    /// <summary>The PC's culture and clock.</summary>
    private readonly DisplayContext _display;
    /// <summary>Reads the current settings.</summary>
    private readonly Func<AppSettings> _settings;

    /// <summary>Creates the view model; it follows the log's changes.</summary>
    /// <param name="log">The observing log.</param>
    /// <param name="strings">The text lookup.</param>
    /// <param name="settings">Reads the current settings.</param>
    /// <param name="display">The PC's culture and clock; the current one by default.</param>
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

    /// <summary>The editor's rating choices: Not rated, then Excellent to Bad.</summary>
    public IReadOnlyList<Option<Rating>> RatingOptions { get; }

    /// <summary>The log's entries, newest first.</summary>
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

    /// <summary>"Forecast vs what you saw".</summary>
    public string AccuracyHeading => _strings["Forecast vs what you saw"];

    /// <summary>
    /// Per score: its title, "6 of 9 nights within one step" and, when the forecast leans one way, how far.
    /// </summary>
    public IReadOnlyList<IReadOnlyList<string>> Accuracy
    {
        get
        {
            var text = new Text(_strings, _display.Culture);
            return LogAccuracy.Compute(_log.Entries).Select(a => AccuracyLines(a, text)).ToList();
        }
    }

    /// <summary>One score's accuracy lines.</summary>
    /// <param name="accuracy">One score's accuracy.</param>
    /// <param name="text">The text lookup.</param>
    /// <returns>The title, the nights within one step and, when it leans one way, how far.</returns>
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

    /// <summary>The entry with this id.</summary>
    /// <param name="id">The entry's id.</param>
    /// <returns>The entry, or null.</returns>
    public LogEntry? Entry(Guid id) => _log.Entries.FirstOrDefault(e => e.Id == id);
    /// <summary>Adds or replaces an entry, stamped with the time of the edit.</summary>
    /// <param name="entry">The entry.</param>
    /// <exception cref="IOException">The log can't be written.</exception>
    /// <exception cref="UnauthorizedAccessException">The log's folder or file can't be written.</exception>
    public void Save(LogEntry entry) => _log.Save(entry);
    /// <summary>Deletes an entry; an unknown id does nothing.</summary>
    /// <param name="id">The entry's id.</param>
    /// <exception cref="IOException">The log can't be written.</exception>
    /// <exception cref="UnauthorizedAccessException">The log's folder or file can't be written.</exception>
    public void Delete(Guid id) => _log.Delete(id);

    /// <summary>
    /// A new entry for the night on screen: at the start of its dark hours (else now), at its place, with its forecast.
    /// </summary>
    /// <param name="night">The night on screen, or null.</param>
    /// <param name="place">Its place, or null.</param>
    /// <param name="now">The current time.</param>
    /// <returns>The draft entry.</returns>
    public static LogEntry Draft(NightForecast? night, Place? place, double now)
    {
        var start = night?.Window.DarkInterval?.Start ?? (night?.Window.DarkHours.Count > 0 ? night.Window.DarkHours[0] : now);
        var hasHours = night is { Hours.Count: > 0 };
        return new LogEntry(Guid.NewGuid(), start, place?.Name ?? "", now, place?.Id,
            hasHours ? night!.Planetary.Rating : null, hasHours ? night!.DeepSky.Rating : null);
    }

    /// <summary>e.g. "Thu 10 Dec 18:05", on the PC's clock.</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="formats">The formatters.</param>
    /// <returns>The date and time.</returns>
    private string Date(double time, Formats formats)
    {
        var instant = NodaTime.Instant.FromUnixTimeMilliseconds((long)(time * 1000));
        var zone = NodaTime.DateTimeZone.ForOffset(_display.DeviceOffset(instant));
        return formats.DateTime(time, zone);
    }

    /// <summary>The sky as seen, e.g. "Seeing: Good · Transparency: Fair".</summary>
    /// <param name="entry">The entry.</param>
    /// <param name="text">The text lookup.</param>
    /// <returns>The line, or null when neither is rated.</returns>
    private static string? Seen(LogEntry entry, Text text)
    {
        var scores = new ScoreText(text, new Formats(text, DisplayContext.Current));
        var parts = new List<string>();
        if (entry.Seeing is { } seeing) parts.Add(text.T("Seeing: %@", scores.RatingLabel(seeing)));
        if (entry.Transparency is { } transparency) parts.Add(text.T("Transparency: %@", scores.RatingLabel(transparency)));
        return parts.Count == 0 ? null : string.Join(" · ", parts);
    }

    /// <summary>The forecast logged with the entry.</summary>
    /// <param name="entry">The entry.</param>
    /// <param name="text">The text lookup.</param>
    /// <returns>The line, or null when it wasn't forecast.</returns>
    private static string? Forecast(LogEntry entry, Text text)
    {
        if (entry.ForecastPlanetary is not { } planetary || entry.ForecastDeepSky is not { } deepSky) return null;
        var scores = new ScoreText(text, new Formats(text, DisplayContext.Current));
        return text.T("Forecast: Planetary %@ · Deep sky %@", scores.RatingLabel(planetary), scores.RatingLabel(deepSky));
    }
}
