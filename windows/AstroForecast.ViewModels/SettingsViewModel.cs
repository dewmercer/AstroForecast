using AstroForecast.Core.OpenMeteo;
using CommunityToolkit.Mvvm.ComponentModel;

namespace AstroForecast.ViewModels;

/// One choice in a settings list. A null value is "Automatic (region)".
public sealed record Option<T>(string Label, T? Value) where T : struct;

/// Units, time display, coordinate format and the Moon option, saved as they change.
public sealed class SettingsViewModel : ObservableObject
{
    private readonly AppStore _store;
    private readonly DisplayContext _display;

    public SettingsViewModel(AppStore store, IStrings strings, DisplayContext? display = null)
    {
        _store = store;
        _display = display ?? DisplayContext.Current;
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

    /// The unit in use: the chosen one, or the region's.
    public SpeedUnit EffectiveSpeedUnit => SpeedUnit ?? _display.DefaultSpeedUnit;
    public TemperatureUnit EffectiveTemperatureUnit => TemperatureUnit ?? _display.DefaultTemperatureUnit;
}
