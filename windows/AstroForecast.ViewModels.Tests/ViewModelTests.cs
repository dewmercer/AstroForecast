// windows/AstroForecast.ViewModels.Tests/ViewModelTests.cs
//
// Purpose:
//   Tests for the nights view model, with a fixture fetcher and a test harness.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using System.Globalization;
using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;
using AstroForecast.Core.Notifications;
using AstroForecast.Core.OpenMeteo;
using AstroForecast.ViewModels;
using NodaTime;

namespace AstroForecast.ViewModels.Tests;

/// <summary>Answers forecast and air-quality requests from the London fixtures, or fails when offline.</summary>
internal sealed class FixtureFetcher : IHttpFetcher
{
    /// <summary>Whether requests fail as if offline.</summary>
    public bool Offline;
    /// <summary>How many requests were made.</summary>
    public int Calls;
    /// <summary>Every weather forecast request, oldest first.</summary>
    public readonly List<string> ForecastUrls = [];

    /// <summary>Reads a fixture.</summary>
    /// <param name="name">The file's name without .json.</param>
    /// <returns>Its bytes.</returns>
    private static byte[] Read(string name) => File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, "Fixtures", name + ".json"));

    /// <summary>Answers from the fixtures, recording forecast URLs.</summary>
    /// <param name="url">The URL.</param>
    /// <param name="cancellationToken">Ignored.</param>
    /// <returns>The body, or a failed task when offline.</returns>
    public Task<byte[]> GetAsync(string url, CancellationToken cancellationToken)
    {
        Calls++;
        // The models' cloud spread comes from the same host; only the forecast requests are recorded.
        if (new Uri(url).Host == "api.open-meteo.com" && !url.Contains("hourly=cloud_cover&")) ForecastUrls.Add(url);
        if (Offline) return Task.FromException<byte[]>(new HttpRequestException("offline"));
        return Task.FromResult(new Uri(url).Host == "air-quality-api.open-meteo.com" ? Read("air-quality-london") : Read("forecast-london"));
    }

    /// <summary>The first hour of the London fixture.</summary>
    public static double FirstHour => OpenMeteoDecoder.Forecast(Read("forecast-london")).Hours[0].Time;
}

/// <summary>A store in a fresh folder, a client over the fixture fetcher, and a nights view model with a settable clock.</summary>
internal sealed class Harness
{
    /// <summary>A fresh folder in the temporary folder.</summary>
    public readonly string Directory = Path.Combine(Path.GetTempPath(), "AFTest-" + Guid.NewGuid());
    /// <summary>The fixture fetcher.</summary>
    public readonly FixtureFetcher Fetcher = new();
    /// <summary>The current time, Unix seconds.</summary>
    public double Now = FixtureFetcher.FirstHour + 15 * 3600;  // 15:00 London on the fixture's first day
    /// <summary>The app's saved state.</summary>
    public readonly AppStore Store;
    /// <summary>The nights view model under test.</summary>
    public readonly NightsViewModel Nights;
    /// <summary>London, with a fixed id.</summary>
    public static readonly Place London = new(Guid.Parse("00000000-0000-0000-0000-000000000001"), "London", Coordinate.Create(51.51, -0.13)!.Value);

    /// <summary>Creates the store, client and view model.</summary>
    /// <param name="withPlace">Whether to save London first; true by default.</param>
    public Harness(bool withPlace = true)
    {
        Store = new AppStore(Directory);
        if (withPlace) Store.AddPlace(London);
        var client = new OpenMeteoClient(Fetcher, new ForecastCache(Path.Combine(Directory, "cache")), () => Now);
        var display = new DisplayContext(CultureInfo.GetCultureInfo("en-GB"), _ => Offset.Zero);
        Nights = new NightsViewModel(client, Store, new SourceStrings(), display, () => Now);
    }
}

/// <summary>Tests for Nights view model.</summary>
public class NightsViewModelTests
{
    /// <summary>Test: Nights view model shows unavailable without cache.</summary>
    [Fact]
    public async Task NightsViewModel_ShowsUnavailableWithoutCache()
    {
        var h = new Harness();
        h.Fetcher.Offline = true;
        await h.Nights.LoadAsync();
        Assert.Equal(NightsState.Unavailable, h.Nights.State);
        Assert.Equal("You’re offline and there’s no saved forecast for this place yet.", h.Nights.ErrorMessage);
        Assert.Empty(h.Nights.Nights);
    }

    /// <summary>
    /// After a place loads, the other places' caches are warmed in one combined request; off unless asked for.
    /// </summary>
    [Fact]
    public async Task NightsViewModel_PrefetchesTheOtherPlaces()
    {
        var h = new Harness();
        h.Store.AddPlace(new Place(Guid.NewGuid(), "Paris", Coordinate.Create(48.86, 2.35)!.Value));
        h.Store.AddPlace(new Place(Guid.NewGuid(), "Rome", Coordinate.Create(41.9, 12.5)!.Value));
        await h.Nights.LoadAsync();
        Assert.Null(h.Nights.Prefetch);
        Assert.DoesNotContain(h.Fetcher.ForecastUrls, u => u.Split("latitude=")[1].Split('&')[0].Contains(','));

        h.Nights.PrefetchesOtherPlaces = true;
        await h.Nights.LoadAsync(forceRefresh: true);
        await h.Nights.Prefetch!;
        Assert.Contains(h.Fetcher.ForecastUrls, u => u.Contains("latitude=48.85,41.90&longitude=2.35,12.50"));
    }

    /// <summary>Test: Nights view model shows no place without places.</summary>
    [Fact]
    public async Task NightsViewModel_ShowsNoPlaceWithoutPlaces()
    {
        var h = new Harness(withPlace: false);
        await h.Nights.LoadAsync();
        Assert.Equal(NightsState.NoPlace, h.Nights.State);
        Assert.Equal(0, h.Fetcher.Calls);
    }

    /// <summary>
    /// An open window's first night turns from "Tonight" to "This Morning", with the morning's date, at midnight at the
    /// place; the nights after it keep their dates and the chosen night stays chosen.
    /// </summary>
    [Fact]
    public async Task NightsViewModel_SaysThisMorningFromMidnight()
    {
        var h = new Harness();
        await h.Nights.LoadAsync();
        var window = h.Nights.Nights[0].Night.Window;
        var evening = window.EveningDate.ToString("ddd d MMM", CultureInfo.GetCultureInfo("en-GB"));
        var morning = window.EveningDate.PlusDays(1).ToString("ddd d MMM", CultureInfo.GetCultureInfo("en-GB"));
        h.Nights.SelectedNight = h.Nights.Nights[2];
        var second = h.Nights.Nights[1].Title;

        h.Now = window.Midnight - 1;
        var before = h.Nights.Nights;
        h.Nights.UpdateForTime();
        Assert.Same(before, h.Nights.Nights);
        Assert.Equal("Tonight · " + evening, h.Nights.Nights[0].Title);

        h.Now = window.Midnight;
        h.Nights.UpdateForTime();
        Assert.Equal("This Morning · " + morning, h.Nights.Nights[0].Title);
        Assert.Equal(second, h.Nights.Nights[1].Title);
        Assert.Equal(h.Nights.Nights[2].Id, h.Nights.SelectedNight!.Id);

        h.Nights.SelectedNight = h.Nights.Nights[0];
        Assert.Equal("This Morning · " + morning, h.Nights.Detail!.Title);
        Assert.StartsWith("This Morning · " + morning + " · London", h.Nights.Detail.ShareText);

        var after = h.Nights.Nights;
        h.Nights.UpdateForTime();
        Assert.Same(after, h.Nights.Nights);
    }

    /// <summary>Test: Nights view model marks stale after six hours.</summary>
    [Fact]
    public async Task NightsViewModel_MarksStaleAfterSixHours()
    {
        var h = new Harness();
        await h.Nights.LoadAsync();
        Assert.Equal(NightsState.Forecast, h.Nights.State);
        Assert.False(h.Nights.IsStale);

        h.Fetcher.Offline = true;
        h.Now += 2 * 3600;
        await h.Nights.LoadAsync();
        Assert.True(h.Nights.IsStale);
        Assert.False(h.Nights.IsDimmed);
        Assert.StartsWith("Offline — showing forecast from ", h.Nights.StaleBanner);

        h.Now += 4 * 3600 + 1;
        await h.Nights.LoadAsync();
        Assert.True(h.Nights.IsStale);
        Assert.True(h.Nights.IsDimmed);

        h.Fetcher.Offline = false;
        await h.Nights.LoadAsync(forceRefresh: true);
        Assert.False(h.Nights.IsStale);
        Assert.False(h.Nights.IsDimmed);
        Assert.Null(h.Nights.StaleBanner);
    }

    /// <summary>Test: Nights view model defaults to tonight first night with dark hours.</summary>
    [Fact]
    public async Task NightsViewModel_DefaultsToTonightFirstNightWithDarkHours()
    {
        var h = new Harness();
        await h.Nights.LoadAsync();
        Assert.Equal(7, h.Nights.Nights.Count);
        var expected = NightForecast.DefaultNight(null, h.Nights.Nights.Select(n => n.Night).ToList());
        Assert.NotNull(expected);
        Assert.Equal(expected!.Id, h.Nights.SelectedNight!.Id);
        Assert.True(h.Nights.Nights[0].IsTonight);
        Assert.StartsWith("Tonight · ", h.Nights.Nights[0].Title);
        Assert.Equal(expected.Id, h.Nights.Detail!.Night.Id);

        var later = h.Nights.Nights[3];
        h.Nights.SelectedNight = later;
        Assert.Equal(later.Id, h.Nights.Detail!.Night.Id);

        // A night without dark hours can't be selected: the default stays.
        await h.Nights.LoadAsync();
        Assert.Equal(later.Id, h.Nights.SelectedNight!.Id);
    }

    /// <summary>Test: Night cards show scores reasons and windows.</summary>
    [Fact]
    public async Task NightCards_ShowScoresReasonsAndWindows()
    {
        var h = new Harness();
        await h.Nights.LoadAsync();
        var tonight = h.Nights.Nights[0];
        Assert.Equal("Planetary", tonight.Planetary.Name);
        Assert.Equal("Deep sky", tonight.DeepSky.Name);
        Assert.InRange(tonight.Planetary.Rating, 1, 5);
        Assert.False(string.IsNullOrEmpty(tonight.Planetary.Reason));
        Assert.Matches(@"^(Dark|No full darkness|No darkness)", tonight.DarknessLine);
        Assert.Equal(tonight.Night.Planetary.Rating > Rating.Bad && tonight.Night.Planetary.Window is not null,
            tonight.Planetary.BestWindow is not null);
        Assert.True(h.Nights.Nights[4].IsLowConfidence);
        Assert.Equal("Low confidence", h.Nights.Nights[4].LowConfidenceText);
    }
}

/// <summary>Tests for App store.</summary>
public class AppStoreTests
{
    /// <summary>Test: App store round trips places and selection.</summary>
    [Fact]
    public void AppStore_RoundTripsPlacesAndSelection()
    {
        var directory = Path.Combine(Path.GetTempPath(), "AFStore-" + Guid.NewGuid());
        var store = new AppStore(directory);
        var paris = new Place(Guid.NewGuid(), "Paris", Coordinate.Create(48.856613, 2.352222)!.Value);
        store.AddPlace(Harness.London);
        store.AddPlace(paris);
        store.UpdateCurrentLocation(Coordinate.Create(40.712776, -74.005974)!.Value, "New York");
        store.SelectedPlaceId = paris.Id;
        store.UpdateSettings(s => s with
        {
            SpeedUnit = SpeedUnit.Knots,
            TimeDisplay = TimeDisplay.Utc,
            IgnoreMoonForDeepSky = true,
            NotificationRule = new NotificationRule(true, paris.Id, ScoreKind.DeepSky, Rating.Excellent, 19, 30),
        });

        var reopened = new AppStore(directory);
        Assert.Equal(["London", "Paris"], reopened.Saved.Select(p => p.Name));
        // Coordinates are rounded to 2 places before storage.
        Assert.Equal(Coordinate.Create(48.86, 2.35), reopened.Saved[1].Coordinate);
        Assert.Equal(paris.Id, reopened.Saved[1].Id);
        Assert.Equal("New York", reopened.Current!.Name);
        Assert.True(reopened.Current.IsCurrentLocation);
        Assert.Equal(Coordinate.Create(40.71, -74.01), reopened.Current.Coordinate);
        Assert.Equal(paris.Id, reopened.SelectedPlaceId);
        Assert.Equal(SpeedUnit.Knots, reopened.Settings.SpeedUnit);
        Assert.Null(reopened.Settings.TemperatureUnit);
        Assert.Equal(TimeDisplay.Utc, reopened.Settings.TimeDisplay);
        Assert.True(reopened.Settings.IgnoreMoonForDeepSky);
        Assert.Equal(new NotificationRule(true, paris.Id, ScoreKind.DeepSky, Rating.Excellent, 19, 30), reopened.Settings.NotificationRule);

        reopened.DeletePlace(paris.Id);
        Assert.Equal(["London"], new AppStore(directory).Saved.Select(p => p.Name));
    }

    /// <summary>Test: App store starts empty on amissing or corrupt file.</summary>
    [Fact]
    public void AppStore_StartsEmptyOnAMissingOrCorruptFile()
    {
        var directory = Path.Combine(Path.GetTempPath(), "AFStore-" + Guid.NewGuid());
        Directory.CreateDirectory(directory);
        File.WriteAllText(Path.Combine(directory, "places.json"), "{ not json");
        File.WriteAllText(Path.Combine(directory, "settings.json"), """{"timeDisplay":"mars"}""");
        var store = new AppStore(directory);
        Assert.Empty(store.Saved);
        Assert.Null(store.Current);
        Assert.Equal(new AppSettings(), store.Settings);
    }

    /// <summary>Test: App store writes invariant numbers under fr fr.</summary>
    [Fact]
    public void AppStore_WritesInvariantNumbersUnderFrFR()
    {
        var saved = CultureInfo.CurrentCulture;
        CultureInfo.CurrentCulture = new CultureInfo("fr-FR");
        try
        {
            var directory = Path.Combine(Path.GetTempPath(), "AFStore-" + Guid.NewGuid());
            new AppStore(directory).AddPlace(Harness.London);
            Assert.Contains("51.51", File.ReadAllText(Path.Combine(directory, "places.json")));
            Assert.Equal(51.51, new AppStore(directory).Saved[0].Coordinate.Latitude);
        }
        finally
        {
            CultureInfo.CurrentCulture = saved;
        }
    }
}

/// <summary>Tests for Night detail.</summary>
public class NightDetailTests
{
    /// <summary>The Mac grid's rows, in order (NightDetailView.rows).</summary>
    private static readonly GridRowKind[] MacRows =
    [
        GridRowKind.Hour, GridRowKind.Planetary, GridRowKind.DeepSky, GridRowKind.Cloud, GridRowKind.CloudLow,
        GridRowKind.CloudMid, GridRowKind.CloudHigh, GridRowKind.Seeing, GridRowKind.Transparency, GridRowKind.Haze,
        GridRowKind.JetStream, GridRowKind.Wind, GridRowKind.Temperature, GridRowKind.DewPoint,
        GridRowKind.MoonAltitude, GridRowKind.MoonIllumination, GridRowKind.Dew,
    ];

    /// <summary>Test: Night detail rows match mac grid.</summary>
    [Fact]
    public async Task NightDetail_RowsMatchMacGrid()
    {
        var h = new Harness();
        h.Store.UpdateSettings(s => s with { SpeedUnit = SpeedUnit.KilometersPerHour, TemperatureUnit = TemperatureUnit.Celsius });
        await h.Nights.LoadAsync();
        var detail = h.Nights.Detail!;
        Assert.Equal(MacRows, detail.Rows.Select(r => r.Kind));
        Assert.Equal(
            ["", "Planetary", "Deep sky", "Cloud", "Low cloud", "Mid cloud", "High cloud", "Seeing", "Transparency",
             "Haze (AOD)", "Jet (km/h)", "Wind (km/h)", "Temp (°C)", "Dew point (°C)", "Moon alt.", "Moon lit", "Dew on optics"],
            detail.Rows.Select(r => r.Title));

        Assert.Equal(detail.Night.Hours.Count, detail.Columns.Count);
        var hour = detail.Night.Hours[0];
        var column = detail.Columns[0];
        Assert.Equal(MacRows.Length, column.Cells.Count);
        Assert.Equal(((int)hour.Planetary.Rating).ToString(CultureInfo.InvariantCulture), column.Cells[1].Text);
        Assert.Equal((int)hour.Planetary.Rating, column.Cells[1].Rating);
        Assert.Equal(Math.Round(hour.Weather.CloudCover, MidpointRounding.AwayFromZero) + "%", column.Cells[3].Text);
        Assert.Equal(Math.Round(hour.Weather.WindSpeed10m * 3.6, MidpointRounding.AwayFromZero).ToString(CultureInfo.InvariantCulture),
            column.Cells[11].Text);
        Assert.StartsWith("≈", column.Cells[7].Tooltip);
        Assert.All(detail.Columns, c => Assert.Equal(MacRows.Length, c.Cells.Count));

        // The highlighted cells are the night's best window.
        var window = detail.Night.Planetary.Window!.Value;
        for (var i = 0; i < detail.Columns.Count; i++)
        {
            var inside = detail.Night.Hours[i].Time >= window.Start && detail.Night.Hours[i].Time < window.End;
            Assert.Equal(detail.Night.Planetary.Rating > Rating.Bad && inside, detail.Columns[i].Cells[1].IsHighlighted);
        }
    }

    /// <summary>Test: Night detail uses miles per hour and fahrenheit when chosen.</summary>
    [Fact]
    public async Task NightDetail_UsesMilesPerHourAndFahrenheitWhenChosen()
    {
        var h = new Harness();
        h.Store.UpdateSettings(s => s with { SpeedUnit = SpeedUnit.MilesPerHour, TemperatureUnit = TemperatureUnit.Fahrenheit });
        await h.Nights.LoadAsync();
        var rows = h.Nights.Detail!.Rows.Select(r => r.Title).ToList();
        Assert.Contains("Wind (mph)", rows);
        Assert.Contains("Temp (°F)", rows);
    }

    /// <summary>Test: Apple format fills specifiers.</summary>
    [Fact]
    public void AppleFormat_FillsSpecifiers()
    {
        Assert.Equal("Cloud 80%", AppleFormat.Apply("Cloud %lld%%", 80));
        Assert.Equal("Moon 78% · rises 21:40", AppleFormat.Apply("Moon %@ · %@", "78%", "rises 21:40"));
        Assert.Equal("b a", AppleFormat.Apply("%2$@ %1$@", "a", "b"));
    }
}
