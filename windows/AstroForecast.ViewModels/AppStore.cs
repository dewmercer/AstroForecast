using AstroForecast.Core.Forecast;
using AstroForecast.Core.OpenMeteo;
using System.Text.Json;
using System.Text.Json.Serialization;
using AstroForecast.Core.Models;
using AstroForecast.Core.Notifications;

namespace AstroForecast.ViewModels;

public enum SpeedUnit { KilometersPerHour, MilesPerHour, MetersPerSecond, Knots }

public enum TemperatureUnit { Celsius, Fahrenheit }

public enum CoordinateFormat { Decimal, DegreesMinutesSeconds }

/// Which zone times are shown in. Nights are always computed in the place's zone.
public enum TimeDisplay { Local, Utc }

/// A 12- or 24-hour clock for times. Null in the settings follows Windows.
public enum ClockFormat { TwelveHour, TwentyFourHour }

/// The user's display and alert choices (the Mac `AppSettings`). Null units follow the region ("Automatic").
public sealed record AppSettings
{
    public TemperatureUnit? TemperatureUnit { get; init; }
    public SpeedUnit? SpeedUnit { get; init; }
    public CoordinateFormat CoordinateFormat { get; init; } = CoordinateFormat.Decimal;
    public TimeDisplay TimeDisplay { get; init; } = TimeDisplay.Local;
    /// Null follows Windows' time format.
    public ClockFormat? Clock { get; init; }
    /// The Open-Meteo model forecasts come from; best match fills any other model's gaps.
    public WeatherModel WeatherModel { get; init; } = WeatherModel.BestMatch;
    /// Rate deep sky by twilight alone, e.g. for narrowband imaging.
    public bool IgnoreMoonForDeepSky { get; init; }
    /// The observation windows, whether twilight counts and the run of hours a night is scored by.
    public NightRatingOptions NightRating { get; init; } = new();
    public NotificationRule NotificationRule { get; init; } = new();
    /// The place last viewed, so the app reopens on it. Null means the default.
    public Guid? SelectedPlaceId { get; init; }

    public bool Equals(AppSettings? other) =>
        other is not null && TemperatureUnit == other.TemperatureUnit && SpeedUnit == other.SpeedUnit
        && CoordinateFormat == other.CoordinateFormat && TimeDisplay == other.TimeDisplay && Clock == other.Clock
        && WeatherModel == other.WeatherModel
        && IgnoreMoonForDeepSky == other.IgnoreMoonForDeepSky && Equals(NightRating, other.NightRating)
        && NotificationRule == other.NotificationRule
        && SelectedPlaceId == other.SelectedPlaceId;

    public override int GetHashCode() => HashCode.Combine(TemperatureUnit, SpeedUnit, TimeDisplay, NotificationRule, SelectedPlaceId);
}

/// Places and settings as JSON files in one directory (`%LOCALAPPDATA%\AstroForecast` in the app), saved on every
/// change. Coordinates are rounded to 2 places (about 1 km) before they are stored. A missing or unreadable file
/// starts empty.
public sealed class AppStore
{
    private const int SentKeyLimit = 14;
    private readonly string _directory;
    private List<Place> _saved = [];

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

    public AppStore(string directory)
    {
        _directory = directory;
        if (Read<PlacesFile>("places.json") is { } places)
        {
            _saved = places.Saved?.Where(p => p is not null).ToList() ?? [];
            Current = places.Current;
        }
        Settings = Read<AppSettings>("settings.json") ?? new AppSettings();
    }

    /// Raised after any change to places or settings.
    public event EventHandler? Changed;

    public IReadOnlyList<Place> Saved => _saved;
    public Place? Current { get; private set; }
    public AppSettings Settings { get; private set; }

    /// The current location first, then the saved places.
    public IReadOnlyList<Place> AllPlaces => (Current is null ? _saved : _saved.Prepend(Current)).ToList();

    public Guid? SelectedPlaceId
    {
        get => Settings.SelectedPlaceId;
        set => UpdateSettings(s => s with { SelectedPlaceId = value });
    }

    /// The place being forecast: the selected one, falling back to the current location, else the first saved place.
    public Place? SelectedPlace
    {
        get
        {
            var all = AllPlaces;
            return all.FirstOrDefault(p => p.Id == SelectedPlaceId) ?? all.FirstOrDefault();
        }
    }

    public void AddPlace(Place place)
    {
        _saved.Add(place with { Coordinate = place.Coordinate.Rounded(2) });
        SavePlaces();
    }

    public void RenamePlace(Guid id, string name)
    {
        var index = _saved.FindIndex(p => p.Id == id);
        if (index < 0) return;
        _saved[index] = _saved[index] with { Name = name };
        SavePlaces();
    }

    /// Sets (or, with null, clears) a saved place's Bortle class, kept within 1–9.
    public void SetBortle(Guid id, int? bortle)
    {
        var index = _saved.FindIndex(p => p.Id == id);
        if (index < 0) return;
        _saved[index] = _saved[index] with { Bortle = bortle is { } b ? Math.Clamp(b, 1, 9) : null };
        SavePlaces();
    }

    public void MovePlace(int from, int to)
    {
        if (from < 0 || from >= _saved.Count) return;
        var place = _saved[from];
        _saved.RemoveAt(from);
        _saved.Insert(Math.Clamp(to, 0, _saved.Count), place);
        SavePlaces();
    }

    public void DeletePlace(Guid id)
    {
        _saved.RemoveAll(p => p.Id == id);
        SavePlaces();
    }

    /// The saved place within about 1 km of `coordinate`.
    public Place? SavedPlaceNear(Coordinate coordinate) =>
        _saved.FirstOrDefault(p => p.Coordinate.Rounded(2) == coordinate.Rounded(2));

    /// Keeps the same id, so a selection survives a new fix.
    public void UpdateCurrentLocation(Coordinate coordinate, string name)
    {
        Current = new Place(Current?.Id ?? Guid.NewGuid(), name, coordinate.Rounded(2), IsCurrentLocation: true);
        SavePlaces();
    }

    public void ClearCurrentLocation()
    {
        Current = null;
        SavePlaces();
    }

    public void UpdateSettings(Func<AppSettings, AppSettings> change)
    {
        var updated = change(Settings);
        if (updated.Equals(Settings)) return;
        Settings = updated;
        Write("settings.json", Settings);
        Changed?.Invoke(this, EventArgs.Empty);
    }

    /// Nights already alerted, oldest first (the latest 14). Kept in their own file and read fresh each time, because
    /// the headless evening check records them while the app may be open and writing settings.json.
    public IReadOnlyList<string> SentNightKeys => Read<List<string>>("sent-nights.json") ?? [];

    public void RecordSent(string nightKey)
    {
        var keys = SentNightKeys;
        if (keys.Contains(nightKey)) return;
        Write("sent-nights.json", keys.Append(nightKey).TakeLast(SentKeyLimit).ToList());
    }

    public void ClearSentNightKeys() => Write("sent-nights.json", new List<string>());

    private void SavePlaces()
    {
        Write("places.json", new PlacesFile(_saved, Current));
        Changed?.Invoke(this, EventArgs.Empty);
    }

    private T? Read<T>(string name) where T : class
    {
        try
        {
            var path = Path.Combine(_directory, name);
            return File.Exists(path) ? JsonSerializer.Deserialize<T>(File.ReadAllBytes(path), Json) : null;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException or NotSupportedException)
        {
            return null;
        }
    }

    /// Atomic: a temporary file in the same directory, then a replace. A failed write keeps the old file.
    private void Write<T>(string name, T value)
    {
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

    private sealed record PlacesFile(List<Place>? Saved, Place? Current);
}

/// Units as the Apple apps' `UnitKeys` ("C", "F", "kmh", "ms", "mph", "kn"). An unknown key reads as Automatic.
internal sealed class UnitKeyConverter<T>((string Key, T Unit)[] keys) : JsonConverter<T?> where T : struct, Enum
{
    public override bool HandleNull => true;

    public override T? Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        if (reader.TokenType != JsonTokenType.String) { reader.Skip(); return null; }
        var key = reader.GetString();
        foreach (var (k, unit) in keys) if (k == key) return unit;
        return null;
    }

    public override void Write(Utf8JsonWriter writer, T? value, JsonSerializerOptions options)
    {
        if (value is { } unit && keys.FirstOrDefault(k => k.Unit.Equals(unit)).Key is { } key) writer.WriteStringValue(key);
        else writer.WriteNullValue();
    }
}
