// windows/AstroForecast.ViewModels/AppStore.cs
//
// Purpose:
//   The app's places and settings, saved as JSON files.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Forecast;
using AstroForecast.Core.OpenMeteo;
using System.Text.Json;
using System.Text.Json.Serialization;
using AstroForecast.Core.LightPollution;
using AstroForecast.Core.Models;
using AstroForecast.Core.Notifications;

namespace AstroForecast.ViewModels;

/// <summary>Wind and jet-stream speed units.</summary>
public enum SpeedUnit
{
    /// <summary>km/h.</summary>
    KilometersPerHour,
    /// <summary>mph.</summary>
    MilesPerHour,
    /// <summary>m/s.</summary>
    MetersPerSecond,
    /// <summary>Knots.</summary>
    Knots,
}

/// <summary>Temperature units.</summary>
public enum TemperatureUnit
{
    /// <summary>°C.</summary>
    Celsius,
    /// <summary>°F.</summary>
    Fahrenheit,
}

/// <summary>How coordinates are shown: 51.51°, -0.13° or 51°30′27″N, 0°07′40″W.</summary>
public enum CoordinateFormat
{
    /// <summary>Decimal degrees: 51.51°, -0.13°.</summary>
    Decimal,
    /// <summary>Degrees, minutes and seconds: 51°30′27″N, 0°07′40″W.</summary>
    DegreesMinutesSeconds,
}

/// <summary>Which zone times are shown in. Nights are always computed in the place's zone.</summary>
public enum TimeDisplay
{
    /// <summary>The place's own time zone.</summary>
    Local,
    /// <summary>UTC.</summary>
    Utc,
}

/// <summary>A 12- or 24-hour clock for times. Null in the settings follows Windows.</summary>
public enum ClockFormat
{
    /// <summary>A 12-hour clock.</summary>
    TwelveHour,
    /// <summary>A 24-hour clock.</summary>
    TwentyFourHour,
}

/// <summary>
/// The user's display and alert choices (the Mac <c>AppSettings</c>). Null units follow the region ("Automatic").
/// </summary>
public sealed record AppSettings
{
    /// <summary>null follows the region ("Automatic").</summary>
    public TemperatureUnit? TemperatureUnit { get; init; }
    /// <summary>null follows the region ("Automatic"). Applies to surface wind and the jet stream.</summary>
    public SpeedUnit? SpeedUnit { get; init; }
    /// <summary>How coordinates are shown.</summary>
    public CoordinateFormat CoordinateFormat { get; init; } = CoordinateFormat.Decimal;
    /// <summary>Local or UTC times.</summary>
    public TimeDisplay TimeDisplay { get; init; } = TimeDisplay.Local;
    /// <summary>Null follows Windows' time format.</summary>
    public ClockFormat? Clock { get; init; }
    /// <summary>The Open-Meteo model forecasts come from; best match fills any other model's gaps.</summary>
    public WeatherModel WeatherModel { get; init; } = WeatherModel.BestMatch;
    /// <summary>Rate deep sky by twilight alone, e.g. for narrowband imaging.</summary>
    public bool IgnoreMoonForDeepSky { get; init; }
    /// <summary>The observation windows, whether twilight counts and the run of hours a night is scored by.</summary>
    public NightRatingOptions NightRating { get; init; } = new();
    /// <summary>
    /// Any change (on/off, place, score, threshold, time) withdraws the pending alert and forgets the nights already
    /// notified, so the new rule can alert tonight.
    /// </summary>
    public NotificationRule NotificationRule { get; init; } = new();
    /// <summary>The place last viewed, so the app reopens on it. Null means the default.</summary>
    public Guid? SelectedPlaceId { get; init; }
    /// <summary>Look up each place's Bortle class on lightpollutionmap.info; on by default. Classes set by hand are never changed.</summary>
    public bool AutoBortle { get; init; } = true;

    /// <inheritdoc/>
    public bool Equals(AppSettings? other) =>
        other is not null && TemperatureUnit == other.TemperatureUnit && SpeedUnit == other.SpeedUnit
        && CoordinateFormat == other.CoordinateFormat && TimeDisplay == other.TimeDisplay && Clock == other.Clock
        && WeatherModel == other.WeatherModel
        && IgnoreMoonForDeepSky == other.IgnoreMoonForDeepSky && Equals(NightRating, other.NightRating)
        && NotificationRule == other.NotificationRule
        && SelectedPlaceId == other.SelectedPlaceId && AutoBortle == other.AutoBortle;

    /// <inheritdoc/>
    public override int GetHashCode() => HashCode.Combine(TemperatureUnit, SpeedUnit, TimeDisplay, NotificationRule, SelectedPlaceId);
}

/// <summary>
/// Places and settings as JSON files in one directory (<c>%LOCALAPPDATA%\AstroForecast</c> in the app), saved on every
/// change. Coordinates are rounded to 2 places (about 1 km) before they are stored. A missing or unreadable file starts
/// empty.
/// </summary>
public sealed class AppStore
{
    /// <summary>How many sent-alert keys are kept.</summary>
    private const int SentKeyLimit = 14;
    /// <summary>The folder holding places.json, settings.json and sent-nights.json.</summary>
    private readonly string _directory;
    /// <summary>
    /// The files that exist but couldn't be read (locked by a virus scanner, say): they are never written this session,
    /// so defaults in memory can't replace what is on disk. Files that read but don't decode are overwritten as before.
    /// </summary>
    private readonly HashSet<string> _unreadable = [];
    /// <summary>The saved places, in the user's order.</summary>
    private readonly List<Place> _saved = [];

    /// <summary>How the files are written and read: camel case, the Apple apps' unit keys, enums as strings.</summary>
    public static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
        WriteIndented = true,
        Converters =
        {
            new UnitKeyConverter<TemperatureUnit>([("C", TemperatureUnit.Celsius), ("F", TemperatureUnit.Fahrenheit)]),
            new UnitKeyConverter<SpeedUnit>([
                ("kmh", SpeedUnit.KilometersPerHour), ("ms", SpeedUnit.MetersPerSecond),
                ("mph", SpeedUnit.MilesPerHour), ("kn", SpeedUnit.Knots),
            ]),
            new JsonStringEnumConverter(JsonNamingPolicy.CamelCase, allowIntegerValues: false),
        },
    };

    /// <summary>Loads the places and settings from the folder; a missing or unreadable file starts empty.</summary>
    /// <param name="directory">The folder; created on the first write.</param>
    public AppStore(string directory)
    {
        _directory = directory;
        if (Read<PlacesFile>("places.json") is { } places)
        {
            _saved.AddRange(places.Saved?.Where(p => p is not null) ?? []);
            Current = places.Current;
        }
        Settings = Read<AppSettings>("settings.json") ?? new AppSettings();
    }

    /// <summary>Raised after any change to places or settings.</summary>
    public event EventHandler? Changed;

    /// <summary>The saved places, in the user's order.</summary>
    public IReadOnlyList<Place> Saved => _saved;
    /// <summary>The current-location place, or null.</summary>
    public Place? Current { get; private set; }
    /// <summary>The user's settings.</summary>
    public AppSettings Settings { get; private set; }

    /// <summary>The current location first, then the saved places.</summary>
    public IReadOnlyList<Place> AllPlaces => (Current is null ? _saved : _saved.Prepend(Current)).ToList();

    /// <summary>
    /// The place last viewed, so the app reopens on it. null means the default (see <c>ForecastViewModel</c>).
    /// </summary>
    public Guid? SelectedPlaceId
    {
        get => Settings.SelectedPlaceId;
        set => UpdateSettings(s => s with { SelectedPlaceId = value });
    }

    /// <summary>
    /// The place being forecast: the selected one, falling back to the current location, else the first saved place.
    /// </summary>
    public Place? SelectedPlace
    {
        get
        {
            var all = AllPlaces;
            return all.FirstOrDefault(p => p.Id == SelectedPlaceId) ?? all.FirstOrDefault();
        }
    }

    /// <summary>Adds a saved place.</summary>
    /// <param name="place">The place; its coordinate is rounded to 2 places.</param>
    public void AddPlace(Place place)
    {
        _saved.Add(place with { Coordinate = place.Coordinate.Rounded(2) });
        SavePlaces();
    }

    /// <summary>Renames a saved place; an unknown id does nothing.</summary>
    /// <param name="id">The place's id.</param>
    /// <param name="name">The new name.</param>
    public void RenamePlace(Guid id, string name)
    {
        var index = _saved.FindIndex(p => p.Id == id);
        if (index < 0) return;
        _saved[index] = _saved[index] with { Name = name };
        SavePlaces();
    }

    /// <summary>Sets (or, with null, clears) a saved place's Bortle class, kept within 1–9.</summary>
    /// <param name="id">The place's id.</param>
    /// <param name="bortle">The class, clamped to 1–9, or null.</param>
    public void SetBortle(Guid id, int? bortle)
    {
        var index = _saved.FindIndex(p => p.Id == id);
        if (index < 0) return;
        _saved[index] = _saved[index] with
        {
            Bortle = bortle is { } b ? Math.Clamp(b, 1, 9) : null, BortleIsAutomatic = false, BortlePulledAt = null,
        };
        SavePlaces();
    }

    /// <summary>The saved place or the current location with an id.</summary>
    /// <param name="id">The place's id.</param>
    /// <returns>The place, or null when there is none.</returns>
    public Place? Place(Guid id) => AllPlaces.FirstOrDefault(p => p.Id == id);

    /// <summary>
    /// Applies an automatic Bortle lookup to the current location or a saved place. A class the user set is never
    /// replaced; a null class clears an automatic one. Does nothing when the place is gone.
    /// </summary>
    /// <param name="id">The place's id.</param>
    /// <param name="bortle">The looked-up class (1 to 9, clamped), or null to clear an automatic class.</param>
    /// <param name="pulledAt">Where it was looked up.</param>
    public void ApplyAutomaticBortle(Guid id, int? bortle, Coordinate pulledAt)
    {
        int? clamped = bortle is { } b ? Math.Clamp(b, 1, 9) : null;
        if (Current?.Id == id)
        {
            Current = AutoBortlePolicy.Applying(clamped, pulledAt, Current);
            SavePlaces();
            return;
        }
        var index = _saved.FindIndex(p => p.Id == id);
        if (index < 0) return;
        _saved[index] = AutoBortlePolicy.Applying(clamped, pulledAt, _saved[index]);
        SavePlaces();
    }

    /// <summary>Moves a saved place; an index out of range does nothing.</summary>
    /// <param name="from">The place's index now.</param>
    /// <param name="to">The index to move it to.</param>
    public void MovePlace(int from, int to)
    {
        if (from < 0 || from >= _saved.Count) return;
        var place = _saved[from];
        _saved.RemoveAt(from);
        _saved.Insert(Math.Clamp(to, 0, _saved.Count), place);
        SavePlaces();
    }

    /// <summary>Deletes a saved place. An evening alert set for it falls back to the current location.</summary>
    /// <param name="id">The place's id.</param>
    public void DeletePlace(Guid id)
    {
        _saved.RemoveAll(p => p.Id == id);
        SavePlaces();
    }

    /// <summary>The saved place within about 1 km of <c>coordinate</c>.</summary>
    /// <param name="coordinate">The place.</param>
    /// <returns>The place, or null.</returns>
    public Place? SavedPlaceNear(Coordinate coordinate) =>
        _saved.FirstOrDefault(p => p.Coordinate.Rounded(2) == coordinate.Rounded(2));

    /// <summary>Keeps the same id, so a selection survives a new fix.</summary>
    /// <param name="coordinate">The device's location.</param>
    /// <param name="name">Its name.</param>
    public void UpdateCurrentLocation(Coordinate coordinate, string name)
    {
        Current = Current is { } moved
            ? moved with { Name = name, Coordinate = coordinate.Rounded(2), IsCurrentLocation = true }
            : new Place(Guid.NewGuid(), name, coordinate.Rounded(2), IsCurrentLocation: true);
        SavePlaces();
    }

    /// <summary>Forgets the current location.</summary>
    public void ClearCurrentLocation()
    {
        Current = null;
        SavePlaces();
    }

    /// <summary>Changes the settings and saves them; an edit that changes nothing does nothing.</summary>
    /// <param name="change">The edit.</param>
    public void UpdateSettings(Func<AppSettings, AppSettings> change)
    {
        var updated = change(Settings);
        if (updated.Equals(Settings)) return;
        Settings = updated;
        Write("settings.json", Settings);
        Changed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>
    /// Nights already alerted, oldest first (the latest 14). Kept in their own file and read fresh each time, because
    /// the headless evening check records them while the app may be open and writing settings.json.
    /// </summary>
    public IReadOnlyList<string> SentNightKeys => Read<List<string>>("sent-nights.json") ?? [];

    /// <summary>Remembers a sent alert, keeping the latest <c>SentKeyLimit</c>.</summary>
    /// <param name="nightKey">The alert's key.</param>
    public void RecordSent(string nightKey)
    {
        var keys = SentNightKeys;
        if (keys.Contains(nightKey)) return;
        Write("sent-nights.json", keys.Append(nightKey).TakeLast(SentKeyLimit).ToList());
    }

    /// <summary>Forgets every sent alert, so a changed rule can alert tonight.</summary>
    public void ClearSentNightKeys() => Write("sent-nights.json", new List<string>());

    /// <summary>Saves the places and raises <c>Changed</c>.</summary>
    private void SavePlaces()
    {
        Write("places.json", new PlacesFile(_saved, Current));
        Changed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>Reads a JSON file in the folder.</summary>
    /// <param name="name">The file's name.</param>
    /// <returns>Its contents, or null when it is missing or can't be read.</returns>
    private T? Read<T>(string name) where T : class
    {
        try
        {
            var path = Path.Combine(_directory, name);
            if (!File.Exists(path)) return null;
            byte[] bytes;
            try
            {
                bytes = File.ReadAllBytes(path);
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException)
            {
                _unreadable.Add(name);
                return null;
            }
            _unreadable.Remove(name);
            return JsonSerializer.Deserialize<T>(bytes, Json);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException or NotSupportedException)
        {
            return null;
        }
    }

    /// <summary>
    /// Atomic: a temporary file in the same directory, then a replace. A failed write keeps the old file, and a file
    /// that couldn't be read at startup is left alone.
    /// </summary>
    /// <param name="name">The file's name.</param>
    /// <param name="value">What to write.</param>
    private void Write<T>(string name, T value)
    {
        if (_unreadable.Contains(name)) return;
        try
        {
            Directory.CreateDirectory(_directory);
            var path = Path.Combine(_directory, name);
            var temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            File.WriteAllBytes(temporary, JsonSerializer.SerializeToUtf8Bytes(value, Json));
            File.Move(temporary, path, overwrite: true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            // Nothing to do: the change stays in memory for this session.
        }
    }

    /// <summary>The places file: the saved places and the current location.</summary>
    /// <param name="Saved">The saved places.</param>
    /// <param name="Current">The current-location place, or null.</param>
    private sealed record PlacesFile(List<Place>? Saved, Place? Current);
}

/// <summary>
/// Units as the Apple apps' <c>UnitKeys</c> ("C", "F", "kmh", "ms", "mph", "kn"). An unknown key reads as Automatic.
/// </summary>
/// <param name="keys">The unit keys and the units they stand for.</param>
internal sealed class UnitKeyConverter<T>((string Key, T Unit)[] keys) : JsonConverter<T?> where T : struct, Enum
{
    /// <inheritdoc/>
    public override bool HandleNull => true;

    /// <inheritdoc/>
    public override T? Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        if (reader.TokenType != JsonTokenType.String) { reader.Skip(); return null; }
        var key = reader.GetString();
        foreach (var (k, unit) in keys) if (k == key) return unit;
        return null;
    }

    /// <inheritdoc/>
    public override void Write(Utf8JsonWriter writer, T? value, JsonSerializerOptions options)
    {
        if (value is { } unit && keys.FirstOrDefault(k => k.Unit.Equals(unit)).Key is { } key) writer.WriteStringValue(key);
        else writer.WriteNullValue();
    }
}
