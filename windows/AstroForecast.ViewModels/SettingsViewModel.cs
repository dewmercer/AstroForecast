// windows/AstroForecast.ViewModels/SettingsViewModel.cs
//
// Purpose:
//   The Settings page's view model: units, time display, weather model, the Moon and observing.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Forecast;
using AstroForecast.Core.OpenMeteo;
using CommunityToolkit.Mvvm.ComponentModel;

namespace AstroForecast.ViewModels;

/// <summary>One choice in a settings list. A null value is "Automatic (region)".</summary>
/// <param name="Label">The choice's label.</param>
/// <param name="Value">The value chosen, or null for "Automatic (region)".</param>
public sealed record Option<T>(string Label, T? Value) where T : struct;

/// <summary>Units, time display, coordinate format, the Moon option and observing, saved as they change.</summary>
public sealed class SettingsViewModel : ObservableObject
{
    /// <summary>The app's saved state.</summary>
    private readonly AppStore _store;
    /// <summary>The region and culture the defaults follow.</summary>
    private readonly DisplayContext _display;
    /// <summary>The text lookup.</summary>
    private readonly IStrings _strings;

    /// <summary>New windows: the evening, then the hours before dawn.</summary>
    private static readonly ObservationWindow[] SuggestedWindows = [new(19, 24), new(4, 6)];

    /// <summary>Creates the view model and offers its choices in the user's language.</summary>
    /// <param name="store">The app's saved state.</param>
    /// <param name="strings">The text lookup.</param>
    /// <param name="display">The region and culture; the PC's by default.</param>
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

    /// <summary>Temperature units: Automatic, °C, °F.</summary>
    public IReadOnlyList<Option<TemperatureUnit>> TemperatureOptions { get; }
    /// <summary>Speed units: Automatic, km/h, m/s, mph, knots.</summary>
    public IReadOnlyList<Option<SpeedUnit>> SpeedOptions { get; }
    /// <summary>Time display: local or UTC.</summary>
    public IReadOnlyList<Option<TimeDisplay>> TimeOptions { get; }
    /// <summary>Clock: the Windows setting, 12-hour or 24-hour.</summary>
    public IReadOnlyList<Option<ClockFormat>> ClockOptions { get; }
    /// <summary>Best match, then the models by name (names are not translated).</summary>
    public IReadOnlyList<Option<WeatherModel>> WeatherModelOptions { get; }
    /// <summary>Coordinate format: decimal or degrees, minutes, seconds.</summary>
    public IReadOnlyList<Option<CoordinateFormat>> CoordinateOptions { get; }

    /// <summary>The chosen temperature unit, or null for the region's.</summary>
    public TemperatureUnit? TemperatureUnit
    {
        get => _store.Settings.TemperatureUnit;
        set => _store.UpdateSettings(s => s with { TemperatureUnit = value });
    }

    /// <summary>The chosen speed unit, or null for the region's.</summary>
    public SpeedUnit? SpeedUnit
    {
        get => _store.Settings.SpeedUnit;
        set => _store.UpdateSettings(s => s with { SpeedUnit = value });
    }

    /// <summary>Local or UTC times.</summary>
    public TimeDisplay TimeDisplay
    {
        get => _store.Settings.TimeDisplay;
        set => _store.UpdateSettings(s => s with { TimeDisplay = value });
    }

    /// <summary>The weather model forecasts come from.</summary>
    public WeatherModel WeatherModel
    {
        get => _store.Settings.WeatherModel;
        set => _store.UpdateSettings(s => s with { WeatherModel = value });
    }

    /// <summary>The chosen clock, or null for Windows'.</summary>
    public ClockFormat? Clock
    {
        get => _store.Settings.Clock;
        set => _store.UpdateSettings(s => s with { Clock = value });
    }

    /// <summary>Whether times show on a 12-hour clock: the chosen clock, or Windows'.</summary>
    public bool Uses12HourClock => Formats.Is12Hour(Clock, _display.Culture);

    /// <summary>How coordinates are written.</summary>
    public CoordinateFormat CoordinateFormat
    {
        get => _store.Settings.CoordinateFormat;
        set => _store.UpdateSettings(s => s with { CoordinateFormat = value });
    }

    /// <summary>Look up each place's Bortle class automatically (lightpollutionmap.info).</summary>
    public bool AutoBortle
    {
        get => _store.Settings.AutoBortle;
        set => _store.UpdateSettings(s => s with { AutoBortle = value });
    }

    /// <summary>Rate deep-sky darkness by the Sun alone, ignoring the Moon.</summary>
    public bool IgnoreMoonForDeepSky
    {
        get => _store.Settings.IgnoreMoonForDeepSky;
        set => _store.UpdateSettings(s => s with { IgnoreMoonForDeepSky = value });
    }

    /// <summary>Observation windows, twilight and the run of hours nights are rated by.</summary>
    public NightRatingOptions NightRating => _store.Settings.NightRating;

    /// <summary>The observation windows, at most two.</summary>
    public IReadOnlyList<ObservationWindow> ObservationWindows => NightRating.Windows;

    /// <summary>Whether another window can be added.</summary>
    public bool CanAddObservationWindow => NightRating.Windows.Count < NightRatingOptions.MaximumWindows;

    /// <summary>Adds the next suggested window (19:00–00:00, then 04:00–06:00).</summary>
    public void AddObservationWindow()
    {
        if (!CanAddObservationWindow) return;
        UpdateNightRating(n => n with { Windows = [.. n.Windows, SuggestedWindows[n.Windows.Count]] });
    }

    /// <summary>Removes a window; an index out of range does nothing.</summary>
    /// <param name="index">The window's index.</param>
    public void RemoveObservationWindow(int index) =>
        UpdateNightRating(n => index < 0 || index >= n.Windows.Count ? n : n with { Windows = n.Windows.Where((_, i) => i != index).ToList() });

    /// <summary>Changes a window's hours; an index out of range does nothing.</summary>
    /// <param name="index">The window's index.</param>
    /// <param name="startHour">The new opening hour, or null to keep it.</param>
    /// <param name="endHour">The new closing hour, or null to keep it.</param>
    public void SetObservationWindow(int index, int? startHour = null, int? endHour = null) =>
        UpdateNightRating(n =>
        {
            if (index < 0 || index >= n.Windows.Count) return n;
            var windows = n.Windows.ToList();
            windows[index] = new ObservationWindow(startHour ?? windows[index].StartHour, endHour ?? windows[index].EndHour);
            return n with { Windows = windows };
        });

    /// <summary>Leave twilight hours out of the scores: the user observes only in full dark.</summary>
    public bool IgnoreTwilight
    {
        get => NightRating.IgnoreTwilight;
        set => UpdateNightRating(n => n with { IgnoreTwilight = value });
    }

    /// <summary>
    /// The run of hours a night is scored by. 1 scores by the best window (<c>BestWindow.Find</c>); more scores by
    /// the best average over that many consecutive rated hours, and a night without such a run has no score.
    /// </summary>
    public int ConsecutiveHours
    {
        get => NightRating.ConsecutiveHours;
        set => UpdateNightRating(n => n with { ConsecutiveHours = value });
    }

    /// <summary>"Window 1", "Window 2".</summary>
    /// <param name="index">The window's index.</param>
    /// <returns>The label.</returns>
    public string WindowLabel(int index) => AppleFormat.Apply(_display.Culture, _strings["Window %lld"], index + 1);

    /// <summary>A window's opening hours, 0–23, on the app's clock.</summary>
    public IReadOnlyList<(string Label, int Hour)> StartHourOptions => HourOptions(0, 23);
    /// <summary>A window's closing hours: 1–24, 24 reading as midnight.</summary>
    public IReadOnlyList<(string Label, int Hour)> EndHourOptions => HourOptions(1, 24);

    /// <summary>Hours as choices, labelled on the app's clock.</summary>
    /// <param name="first">The first hour.</param>
    /// <param name="last">The last hour (24 reads as midnight).</param>
    /// <returns>Each hour's label and value.</returns>
    private IReadOnlyList<(string Label, int Hour)> HourOptions(int first, int last)
    {
        var formats = new Formats(new Text(_strings, _display.Culture), _display, Clock);
        return Enumerable.Range(first, last - first + 1)
            .Select(h => (formats.Time(h % 24 * 3600.0, NodaTime.DateTimeZone.Utc), h)).ToList();
    }

    /// <summary>Changes the night rating options and saves them.</summary>
    /// <param name="change">The edit.</param>
    private void UpdateNightRating(Func<NightRatingOptions, NightRatingOptions> change) =>
        _store.UpdateSettings(s => s with { NightRating = change(s.NightRating) });

    /// <summary>
    /// Puts every setting back to its default: units, time display, clock, coordinates, weather model, the Moon,
    /// observing and the evening alert (turned off). Places, the observing log and the place last viewed are kept. The
    /// caller re-syncs the alert's scheduled task.
    /// </summary>
    public void ResetToDefaults() => _store.UpdateSettings(s => new AppSettings { SelectedPlaceId = s.SelectedPlaceId });

    /// <summary>The unit in use: the chosen one, or the region's.</summary>
    public SpeedUnit EffectiveSpeedUnit => SpeedUnit ?? _display.DefaultSpeedUnit;
    /// <summary>The temperature unit in use: the chosen one, or the region's.</summary>
    public TemperatureUnit EffectiveTemperatureUnit => TemperatureUnit ?? _display.DefaultTemperatureUnit;
}
