// windows/AstroForecast.ViewModels.Tests/PlacesSettingsTests.cs
//
// Purpose:
//   Tests for the places and settings view models.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using AstroForecast.Core.Models;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.Core.Widget;
using AstroForecast.ViewModels;
using NodaTime;

namespace AstroForecast.ViewModels.Tests;

/// <summary>A location service that answers with a set fix.</summary>
/// <param name="fix">The fix it answers with.</param>
internal sealed class FakeLocation(LocationFix fix) : ILocationService
{
    /// <summary>The fix it answers with.</summary>
    public readonly LocationFix Fix = fix;
    /// <summary>Answers with <c>Fix</c>.</summary>
    /// <param name="cancellationToken">Ignored.</param>
    /// <returns>The fix.</returns>
    public Task<LocationFix> LocateAsync(CancellationToken cancellationToken) => Task.FromResult(Fix);
}

/// <summary>Tests for Places settings.</summary>
public class PlacesSettingsTests
{
    /// <summary>Paris, with a fixed id.</summary>
    private static readonly Place Paris = new(Guid.Parse("00000000-0000-0000-0000-000000000002"), "Paris", Coordinate.Create(48.86, 2.35)!.Value);
    /// <summary>British English, with the PC on UTC.</summary>
    private static readonly DisplayContext EnGb = new(CultureInfo.GetCultureInfo("en-GB"), _ => Offset.Zero);

    /// <summary>A places view model over the harness's store.</summary>
    /// <param name="h">The harness.</param>
    /// <param name="fix">The fix the location service answers with.</param>
    /// <returns>The view model.</returns>
    private static PlacesViewModel Places(Harness h, LocationFix fix) =>
        new(h.Store, new FakeLocation(fix), new SourceStrings(), EnGb);

    /// <summary>Test: Places view model without location uses saved places.</summary>
    [Fact]
    public async Task PlacesViewModel_WithoutLocation_UsesSavedPlaces()
    {
        var h = new Harness();
        h.Store.AddPlace(Paris);
        h.Store.UpdateCurrentLocation(Coordinate.Create(40.71, -74.01)!.Value, "Current location");
        var places = Places(h, new LocationFix(LocationStatus.Denied));

        await places.RefreshLocationAsync();

        Assert.Null(h.Store.Current);
        Assert.Equal(["London", "Paris"], places.Rows.Select(r => r.Name));
        Assert.Equal("London", h.Store.SelectedPlace?.Name);
        Assert.Equal("Location access is off. You can turn it on in Settings.", places.LocationMessage);
    }

    /// <summary>Test: Places view model keeps the last fix when location is unavailable.</summary>
    [Fact]
    public async Task PlacesViewModel_KeepsTheLastFixWhenLocationIsUnavailable()
    {
        var h = new Harness();
        h.Store.UpdateCurrentLocation(Coordinate.Create(40.71, -74.01)!.Value, "Current location");
        var places = Places(h, new LocationFix(LocationStatus.Unavailable));

        await places.RefreshLocationAsync();

        Assert.NotNull(h.Store.Current);
        Assert.True(places.Rows[0].IsCurrentLocation);
        Assert.False(places.Rows[0].CanEdit);
        Assert.Null(places.LocationMessage);
    }

    /// <summary>Test: Refused location without places asks for the notice, and Continue adds Rome.</summary>
    [Fact]
    public async Task RefusedLocationWithoutPlaces_AddsRomeOnContinue()
    {
        var h = new Harness(withPlace: false);
        var places = Places(h, new LocationFix(LocationStatus.Denied));
        Assert.True(places.IsSettlingLocation);
        Assert.False(places.NeedsLocationNotice);

        await places.RefreshLocationAsync();
        Assert.False(places.IsSettlingLocation);
        Assert.True(places.NeedsLocationNotice);
        Assert.Empty(h.Store.Saved);

        places.ContinueWithoutLocation();
        Assert.False(places.NeedsLocationNotice);
        Assert.Equal("Rome, Italy", h.Store.SelectedPlace?.Name);
        Assert.Equal(Coordinate.Create(41.89, 12.51), h.Store.SelectedPlace?.Coordinate);
        places.ContinueWithoutLocation();
        Assert.Single(h.Store.Saved);
    }

    /// <summary>Test: The notice isn't needed with places saved, or when location is allowed.</summary>
    /// <param name="status">The location reading's outcome.</param>
    /// <param name="withPlace">Whether London is saved.</param>
    [Theory]
    [InlineData(LocationStatus.Denied, true)]
    [InlineData(LocationStatus.Found, false)]
    [InlineData(LocationStatus.Unavailable, false)]
    public async Task LocationNotice_NotNeeded(LocationStatus status, bool withPlace)
    {
        var h = new Harness(withPlace);
        var places = Places(h, new LocationFix(status, 51.51, -0.13));
        await places.RefreshLocationAsync();
        Assert.False(places.IsSettlingLocation);
        Assert.False(places.NeedsLocationNotice);
        Assert.DoesNotContain(h.Store.Saved, p => p.Name == "Rome, Italy");
    }

    /// <summary>Test: Location is rounded before use.</summary>
    [Fact]
    public async Task LocationIsRoundedBeforeUse()
    {
        var h = new Harness(withPlace: false);
        var places = Places(h, new LocationFix(LocationStatus.Found, 51.507351, -0.127758));

        await places.RefreshLocationAsync();

        Assert.Equal(Coordinate.Create(51.51, -0.13), h.Store.Current?.Coordinate);
        Assert.Equal("Current location", h.Store.Current?.Name);
        Assert.Equal(LocationRounding.Round(51.507351, -0.127758), Coordinate.Create(51.51, -0.13));
        Assert.DoesNotContain("51.5073", File.ReadAllText(Path.Combine(h.Directory, "places.json")));
    }

    /// <summary>Test: Places view model delete selected falls back.</summary>
    [Fact]
    public void PlacesViewModel_DeleteSelected_FallsBack()
    {
        var h = new Harness();
        h.Store.AddPlace(Paris);
        h.Store.SelectedPlaceId = Paris.Id;
        var places = Places(h, new LocationFix(LocationStatus.Denied));

        places.Delete(Paris.Id);

        var expected = WidgetPlace.Resolve(WidgetPlaceChoice.SameAsApp, h.Store.Current, h.Store.Saved, h.Store.SelectedPlaceId);
        Assert.Equal(expected, h.Store.SelectedPlace);
        Assert.Equal("London", h.Store.SelectedPlace?.Name);
        Assert.Null(h.Store.SelectedPlaceId);
    }

    /// <summary>Test: Places view model renames and reorders.</summary>
    [Fact]
    public void PlacesViewModel_RenamesAndReorders()
    {
        var h = new Harness();
        h.Store.AddPlace(Paris);
        var places = Places(h, new LocationFix(LocationStatus.Denied));

        places.Rename(Paris.Id, "  Paris Observatory  ");
        places.Rename(Paris.Id, "   ");  // blank names are ignored
        places.MoveUp(Paris.Id);

        Assert.Equal(["Paris Observatory", "London"], places.Rows.Select(r => r.Name));
        Assert.Equal("51.51°, -0.13°", places.Rows[1].Detail);
        Assert.False(places.Rows[0].CanMoveUp);
        Assert.True(places.Rows[0].CanMoveDown);
    }

    /// <summary>Test: Coordinate entry accepts locale decimal.</summary>
    [Fact]
    public async Task CoordinateEntry_AcceptsLocaleDecimal()
    {
        var h = new Harness(withPlace: false);
        var fr = new DisplayContext(CultureInfo.GetCultureInfo("fr-FR"), _ => Offset.Zero);
        var client = new OpenMeteoClient(h.Fetcher, new ForecastCache(Path.Combine(h.Directory, "cache")), () => h.Now);
        var add = new AddPlaceViewModel(client, new SourceStrings(), fr, h.Store, debounce: TimeSpan.Zero);

        add.Query = "48,85 2,35";
        await add.UpdateAsync();
        Assert.Equal(Coordinate.Create(48.85, 2.35), add.ParsedCoordinate);
        Assert.Equal(0, h.Fetcher.Calls);

        add.Query = "48,85; 2,35";
        await add.UpdateAsync();
        Assert.Equal(Coordinate.Create(48.85, 2.35), add.ParsedCoordinate);

        // Unnamed coordinates are named after themselves, in the locale's format.
        var place = add.PlaceFrom(add.ParsedCoordinate!.Value, "  ");
        Assert.Equal("48,85°, 2,35°", place.Name);

        add.Query = "95 200";
        await add.UpdateAsync();
        Assert.Null(add.ParsedCoordinate);
    }

    /// <summary>Test: Coordinates format as degrees minutes seconds.</summary>
    [Fact]
    public void Coordinates_FormatAsDegreesMinutesSeconds()
    {
        var f = new Formats(new Text(new SourceStrings(), CultureInfo.GetCultureInfo("en-GB")), EnGb);
        var london = Coordinate.Create(51.5072, -0.1276)!.Value;
        Assert.Equal("51°30′26″N, 0°07′39″W", f.Coordinate(london, CoordinateFormat.DegreesMinutesSeconds));
        Assert.Equal("51.51°, -0.13°", f.Coordinate(london, CoordinateFormat.Decimal));
    }

    /// <summary>Test: Clock chosen clock overrides the culture.</summary>
    [Fact]
    public void Clock_ChosenClockOverridesTheCulture()
    {
        var us = CultureInfo.GetCultureInfo("en-US");
        var text = new Text(new SourceStrings(), us);
        var display = new DisplayContext(us, _ => Offset.Zero);
        const double sixPm = 1_765_389_600;  // 2025-12-10 18:00 UTC
        var utc = DateTimeZone.Utc;

        Assert.Equal("06:00 PM", new Formats(text, display).Time(sixPm, utc));
        Assert.Equal("18:00", new Formats(text, display, ClockFormat.TwentyFourHour).Time(sixPm, utc));
        Assert.Equal("18", new Formats(text, display, ClockFormat.TwentyFourHour).Hour(sixPm, utc));
        var gb = CultureInfo.GetCultureInfo("en-GB");
        Assert.Equal("06:00 pm", new Formats(new Text(new SourceStrings(), gb), EnGb, ClockFormat.TwelveHour).Time(sixPm, utc));
        Assert.Equal("18:00", new Formats(new Text(new SourceStrings(), gb), EnGb).Time(sixPm, utc));
    }

    /// <summary>Test: Settings clock is saved and defaults to windows.</summary>
    [Fact]
    public void Settings_ClockIsSavedAndDefaultsToWindows()
    {
        var h = new Harness();
        var settings = new SettingsViewModel(h.Store, new SourceStrings(), new(CultureInfo.GetCultureInfo("en-US"), _ => Offset.Zero));
        Assert.Null(settings.Clock);
        Assert.True(settings.Uses12HourClock);
        Assert.Equal("Windows setting", settings.ClockOptions[0].Label);
        Assert.Null(settings.ClockOptions[0].Value);

        settings.Clock = ClockFormat.TwentyFourHour;
        Assert.False(settings.Uses12HourClock);
        Assert.Equal(ClockFormat.TwentyFourHour, new AppStore(h.Directory).Settings.Clock);
    }

    /// <summary>Test: Settings weather model is saved and defaults to best match.</summary>
    [Fact]
    public void Settings_WeatherModelIsSavedAndDefaultsToBestMatch()
    {
        var h = new Harness();
        var settings = new SettingsViewModel(h.Store, new SourceStrings(), new(CultureInfo.GetCultureInfo("en-GB"), _ => Offset.Zero));
        Assert.Equal(WeatherModel.BestMatch, settings.WeatherModel);
        Assert.Equal(["Best match", "ECMWF", "GFS (NOAA)", "ICON (DWD)", "UK Met Office", "Météo-France", "GEM (Canada)"],
            settings.WeatherModelOptions.Select(o => o.Label));
        settings.WeatherModel = WeatherModel.Ukmo;
        Assert.Equal(WeatherModel.Ukmo, new AppStore(h.Directory).Settings.WeatherModel);
    }

    /// <summary>
    /// The nights come from the chosen model; switching model needs a load (each model has its own cache).
    /// </summary>
    [Fact]
    public async Task Nights_FetchFromTheChosenModel()
    {
        var h = new Harness();
        await h.Nights.LoadAsync();
        Assert.DoesNotContain("models=", h.Fetcher.ForecastUrls.Last());
        Assert.Equal(WeatherModel.BestMatch, h.Nights.ShownModel);
        h.Store.UpdateSettings(s => s with { WeatherModel = WeatherModel.Gfs });
        Assert.True(h.Nights.NeedsLoad);
        await h.Nights.LoadAsync();
        Assert.Contains("models=gfs_seamless,best_match", h.Fetcher.ForecastUrls.Last());
        Assert.Equal(WeatherModel.Gfs, h.Nights.ShownModel);
        Assert.False(h.Nights.NeedsLoad);
    }

    /// <summary>Test: Settings automatic units follow region.</summary>
    [Fact]
    public void Settings_AutomaticUnitsFollowRegion()
    {
        /// <summary>A display context for a culture, at UTC.</summary>
        /// <param name="culture">The culture's name, e.g. "en-US".</param>
        /// <returns>The context.</returns>
        DisplayContext Region(string culture) => new(CultureInfo.GetCultureInfo(culture), _ => Offset.Zero);
        var h = new Harness();

        var us = new SettingsViewModel(h.Store, new SourceStrings(), Region("en-US"));
        Assert.Equal(SpeedUnit.MilesPerHour, us.EffectiveSpeedUnit);
        Assert.Equal(TemperatureUnit.Fahrenheit, us.EffectiveTemperatureUnit);
        Assert.Equal("Automatic (region)", us.SpeedOptions[0].Label);
        Assert.Null(us.SpeedOptions[0].Value);

        var fr = new SettingsViewModel(h.Store, new SourceStrings(), Region("fr-FR"));
        Assert.Equal(SpeedUnit.KilometersPerHour, fr.EffectiveSpeedUnit);
        Assert.Equal(TemperatureUnit.Celsius, fr.EffectiveTemperatureUnit);

        var gb = new SettingsViewModel(h.Store, new SourceStrings(), Region("en-GB"));
        Assert.Equal(SpeedUnit.MilesPerHour, gb.EffectiveSpeedUnit);
        Assert.Equal(TemperatureUnit.Celsius, gb.EffectiveTemperatureUnit);

        // An explicit choice overrides the region, and is stored with the Apple apps' unit keys.
        gb.SpeedUnit = SpeedUnit.Knots;
        gb.TemperatureUnit = TemperatureUnit.Fahrenheit;
        Assert.Equal(SpeedUnit.Knots, gb.EffectiveSpeedUnit);
        var json = File.ReadAllText(Path.Combine(h.Directory, "settings.json"));
        Assert.Contains("\"speedUnit\": \"kn\"", json);
        Assert.Contains("\"temperatureUnit\": \"F\"", json);
        Assert.Equal(SpeedUnit.Knots, new AppStore(h.Directory).Settings.SpeedUnit);
    }

    /// <summary>Test: Settings changes raise one event and round trip.</summary>
    [Fact]
    public void Settings_ChangesRaiseOneEventAndRoundTrip()
    {
        var h = new Harness();
        var settings = new SettingsViewModel(h.Store, new SourceStrings(), EnGb);
        var changes = 0;
        h.Store.Changed += (_, _) => changes++;

        settings.TimeDisplay = TimeDisplay.Utc;
        settings.TimeDisplay = TimeDisplay.Utc;
        settings.IgnoreMoonForDeepSky = true;
        settings.CoordinateFormat = CoordinateFormat.DegreesMinutesSeconds;

        Assert.Equal(3, changes);
        var reloaded = new AppStore(h.Directory).Settings;
        Assert.Equal(TimeDisplay.Utc, reloaded.TimeDisplay);
        Assert.True(reloaded.IgnoreMoonForDeepSky);
        Assert.Equal(CoordinateFormat.DegreesMinutesSeconds, reloaded.CoordinateFormat);
    }

    /// <summary>Test: String key matches the resource generator.</summary>
    [Fact]
    public void StringKey_MatchesTheResourceGenerator()
    {
        // The same names scripts/xcstrings-to-resw.py writes (see its tests).
        Assert.Equal("S_0e91610117029a62", StringKey.Name("Refresh"));
        Assert.Equal("S_ca31a603705d00e5", StringKey.Name("Cloud %lld%%"));
    }

    /// <summary>Test: Apple format fills dot net placeholders.</summary>
    [Fact]
    public void AppleFormat_FillsDotNetPlaceholders()
    {
        var fr = CultureInfo.GetCultureInfo("fr-FR");
        Assert.Equal("Nuages 80 %", AppleFormat.Apply(fr, "Nuages {0} %", 80));
        Assert.Equal("B de A", AppleFormat.Apply(fr, "{1} de {0}", "A", "B"));
    }
}
