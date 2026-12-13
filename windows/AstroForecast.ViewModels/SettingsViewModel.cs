using AstroForecast.Core.Forecast;
using AstroForecast.Core.OpenMeteo;
using CommunityToolkit.Mvvm.ComponentModel;

namespace AstroForecast.ViewModels;

/// One choice in a settings list. A null value is "Automatic (region)".
public sealed record Option<T>(string Label, T? Value) where T : struct;

/// Units, time display, coordinate format, the Moon option and observing, saved as they change.
public sealed class SettingsViewModel : ObservableObject
{
    private readonly AppStore _store;
    private readonly DisplayContext _display;
    private readonly IStrings _strings;

    /// New windows: the evening, then the hours before dawn.
    private static readonly ObservationWindow[] SuggestedWindows = [new(19, 24), new(4, 6)];

    public SettingsViewModel(AppStore store, IStrings strings, DisplayContext? display = null)
    {
        _store = store;
        _display = display ?? DisplayContext.Current;
        _strings = strings;
        var automatic = strings["Automatic (region)"];
        TemperatureOptions =
        [
            new(automatic, null),
            new(Formats.UnitName(ViewModels.TemperatureUnit.Celsius), ViewModels.TemperatureUnit.Celsius),
            new(Formats.UnitName(ViewModels.TemperatureUnit.Fahrenheit), ViewModels.TemperatureUnit.Fahrenheit),
        ];
        SpeedOptions =
        [
            new(automatic, null),
            .. new[] { ViewModels.SpeedUnit.KilometersPerHour, ViewModels.SpeedUnit.MetersPerSecond, ViewModels.SpeedUnit.MilesPerHour, ViewModels.SpeedUnit.Knots }
                .Select(u => new Option<SpeedUnit>(Formats.UnitName(u), u)),
        ];
        TimeOptions = [new(strings["Local"], ViewModels.TimeDisplay.Local), new(strings["UTC"], ViewModels.TimeDisplay.Utc)];
        WeatherModelOptions = WeatherModels.All.Select(m => new Option<WeatherModel>(m switch
        {
            Core.OpenMeteo.WeatherModel.BestMatch => strings["Best match"],
            Core.OpenMeteo.WeatherModel.Ecmwf => "ECMWF",
            Core.OpenMeteo.WeatherModel.Gfs => "GFS (NOAA)",
            Core.OpenMeteo.WeatherModel.Icon => "ICON (DWD)",
            Core.OpenMeteo.WeatherModel.Ukmo => "UK Met Office",
            Core.OpenMeteo.WeatherModel.MeteoFrance => "Météo-France",
            _ => "GEM (Canada)",
        }, m)).ToList();
        ClockOptions =
        [
            new(strings["Windows setting"], null),
            new(strings["12-hour"], ViewModels.ClockFormat.TwelveHour),
            new(strings["24-hour"], ViewModels.ClockFormat.TwentyFourHour),
        ];
        CoordinateOptions =
        [
            new(strings["Decimal"], ViewModels.CoordinateFormat.Decimal),
            new(strings["Degrees, minutes, seconds"], ViewModels.CoordinateFormat.DegreesMinutesSeconds),
        ];
        _store.Changed += (_, _) => OnPropertyChanged(string.Empty);
    }

    public IReadOnlyList<Option<TemperatureUnit>> TemperatureOptions { get; }
    public IReadOnlyList<Option<SpeedUnit>> SpeedOptions { get; }
    public IReadOnlyList<Option<TimeDisplay>> TimeOptions { get; }
    public IReadOnlyList<Option<ClockFormat>> ClockOptions { get; }
    /// Best match, then the models by name (names are not translated).
    public IReadOnlyList<Option<WeatherModel>> WeatherModelOptions { get; }
    public IReadOnlyList<Option<CoordinateFormat>> CoordinateOptions { get; }

    public TemperatureUnit? TemperatureUnit
    {
        get => _store.Settings.TemperatureUnit;
        set => _store.UpdateSettings(s => s with { TemperatureUnit = value });
    }

    public SpeedUnit? SpeedUnit
    {
        get => _store.Settings.SpeedUnit;
        set => _store.UpdateSettings(s => s with { SpeedUnit = value });
    }

    public TimeDisplay TimeDisplay
    {
        get => _store.Settings.TimeDisplay;
        set => _store.UpdateSettings(s => s with { TimeDisplay = value });
    }

    public WeatherModel WeatherModel
    {
        get => _store.Settings.WeatherModel;
        set => _store.UpdateSettings(s => s with { WeatherModel = value });
    }

    public ClockFormat? Clock
    {
        get => _store.Settings.Clock;
        set => _store.UpdateSettings(s => s with { Clock = value });
    }

    /// Whether times show on a 12-hour clock: the chosen clock, or Windows'.
    public bool Uses12HourClock => Formats.Is12Hour(Clock, _display.Culture);

    public CoordinateFormat CoordinateFormat
    {
        get => _store.Settings.CoordinateFormat;
        set => _store.UpdateSettings(s => s with { CoordinateFormat = value });
    }

    public bool IgnoreMoonForDeepSky
    {
        get => _store.Settings.IgnoreMoonForDeepSky;
        set => _store.UpdateSettings(s => s with { IgnoreMoonForDeepSky = value });
    }

    public NightRatingOptions NightRating => _store.Settings.NightRating;

    public IReadOnlyList<ObservationWindow> ObservationWindows => NightRating.Windows;

    public bool CanAddObservationWindow => NightRating.Windows.Count < NightRatingOptions.MaximumWindows;

    /// Adds the next suggested window (19:00–00:00, then 04:00–06:00).
    public void AddObservationWindow()
    {
        if (!CanAddObservationWindow) return;
        UpdateNightRating(n => n with { Windows = [.. n.Windows, SuggestedWindows[n.Windows.Count]] });
    }

    public void RemoveObservationWindow(int index) =>
        UpdateNightRating(n => index < 0 || index >= n.Windows.Count ? n : n with { Windows = n.Windows.Where((_, i) => i != index).ToList() });

    public void SetObservationWindow(int index, int? startHour = null, int? endHour = null) =>
        UpdateNightRating(n =>
        {
            if (index < 0 || index >= n.Windows.Count) return n;
            var windows = n.Windows.ToList();
            windows[index] = new ObservationWindow(startHour ?? windows[index].StartHour, endHour ?? windows[index].EndHour);
            return n with { Windows = windows };
        });

    public bool IgnoreTwilight
    {
        get => NightRating.IgnoreTwilight;
        set => UpdateNightRating(n => n with { IgnoreTwilight = value });
    }

    public int ConsecutiveHours
    {
        get => NightRating.ConsecutiveHours;
        set => UpdateNightRating(n => n with { ConsecutiveHours = value });
    }

    /// "Window 1", "Window 2".
    public string WindowLabel(int index) => AppleFormat.Apply(_display.Culture, _strings["Window %lld"], index + 1);

    /// A window's opening hours (0–23) and closing hours (1–24, 24 reading as midnight), on the app's clock.
    public IReadOnlyList<(string Label, int Hour)> StartHourOptions => HourOptions(0, 23);
    public IReadOnlyList<(string Label, int Hour)> EndHourOptions => HourOptions(1, 24);

    private IReadOnlyList<(string Label, int Hour)> HourOptions(int first, int last)
    {
        var formats = new Formats(new Text(_strings, _display.Culture), _display, Clock);
        return Enumerable.Range(first, last - first + 1)
            .Select(h => (formats.Time(h % 24 * 3600.0, NodaTime.DateTimeZone.Utc), h)).ToList();
    }

    private void UpdateNightRating(Func<NightRatingOptions, NightRatingOptions> change) =>
        _store.UpdateSettings(s => s with { NightRating = change(s.NightRating) });

    /// Puts every setting back to its default: units, time display, clock, coordinates, weather model, the Moon,
    /// observing and the evening alert (turned off). Places, the observing log and the place last viewed are kept.
    /// The caller re-syncs the alert's scheduled task.
    public void ResetToDefaults() => _store.UpdateSettings(s => new AppSettings { SelectedPlaceId = s.SelectedPlaceId });

    /// The unit in use: the chosen one, or the region's.
    public SpeedUnit EffectiveSpeedUnit => SpeedUnit ?? _display.DefaultSpeedUnit;
    public TemperatureUnit EffectiveTemperatureUnit => TemperatureUnit ?? _display.DefaultTemperatureUnit;
}
