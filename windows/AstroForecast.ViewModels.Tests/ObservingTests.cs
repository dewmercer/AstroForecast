// windows/AstroForecast.ViewModels.Tests/ObservingTests.cs
//
// Purpose:
//   Tests for the observing settings, their hour choices and resetting the settings.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Forecast;
using AstroForecast.Core.Notifications;
using AstroForecast.Core.Models;
using AstroForecast.ViewModels;
using System.Globalization;
using NodaTime;

namespace AstroForecast.ViewModels.Tests;

// Observation windows, ignoring twilight, consecutive hours and resetting the settings on Windows.
/// <summary>Tests for Observing.</summary>
public class ObservingTests
{
    /// <summary>British English, with the PC on UTC.</summary>
    private static readonly DisplayContext EnGb = new(CultureInfo.GetCultureInfo("en-GB"), _ => Offset.Zero);

    /// <summary>Test: Observing defaults and round trips.</summary>
    [Fact]
    public void Observing_DefaultsAndRoundTrips()
    {
        var h = new Harness();
        var settings = new SettingsViewModel(h.Store, new SourceStrings(), EnGb);
        Assert.Equal(new NightRatingOptions(), settings.NightRating);

        settings.AddObservationWindow();
        settings.AddObservationWindow();
        Assert.False(settings.CanAddObservationWindow);
        settings.AddObservationWindow();
        settings.SetObservationWindow(1, startHour: 3);
        settings.IgnoreTwilight = true;
        settings.ConsecutiveHours = 3;

        var expected = new NightRatingOptions { Windows = [new(19, 24), new(3, 6)], IgnoreTwilight = true, ConsecutiveHours = 3 };
        Assert.Equal(expected, new AppStore(h.Directory).Settings.NightRating);

        settings.RemoveObservationWindow(0);
        Assert.Equal([new ObservationWindow(3, 6)], new AppStore(h.Directory).Settings.NightRating.Windows);
        Assert.Equal("Window 2", settings.WindowLabel(1));
    }

    /// <summary>Test: Observing hour options follow the clock.</summary>
    [Fact]
    public void Observing_HourOptionsFollowTheClock()
    {
        var h = new Harness();
        var settings = new SettingsViewModel(h.Store, new SourceStrings(), EnGb) { Clock = ClockFormat.TwentyFourHour };
        Assert.Equal(("19:00", 19), settings.StartHourOptions[19]);
        Assert.Equal(("00:00", 24), settings.EndHourOptions[^1]);
        Assert.Equal(24, settings.StartHourOptions.Count);
    }

    /// <summary>Test: Reset restores defaults and keeps the place.</summary>
    [Fact]
    public void Reset_RestoresDefaultsAndKeepsThePlace()
    {
        var h = new Harness();
        var settings = new SettingsViewModel(h.Store, new SourceStrings(), EnGb);
        var selected = h.Store.SelectedPlaceId = Harness.London.Id;
        settings.TimeDisplay = TimeDisplay.Utc;
        settings.Clock = ClockFormat.TwelveHour;
        settings.SpeedUnit = SpeedUnit.Knots;
        settings.IgnoreMoonForDeepSky = true;
        settings.IgnoreTwilight = true;
        h.Store.UpdateSettings(s => s with { NotificationRule = new NotificationRule(Enabled: true) });

        settings.ResetToDefaults();

        var reloaded = new AppStore(h.Directory).Settings;
        Assert.Equal(new AppSettings { SelectedPlaceId = selected }, reloaded);
        Assert.False(reloaded.NotificationRule.Enabled);
    }

    /// <summary>Test: Detail marks windows and frames the scored hours.</summary>
    [Fact]
    public async Task Detail_MarksWindowsAndFramesTheScoredHours()
    {
        var h = new Harness();
        await h.Nights.LoadAsync();
        var plain = h.Nights.Detail!;
        Assert.False(plain.HasObservationWindows);
        Assert.All(plain.Columns, c => Assert.True(c.IsInWindows));
        Assert.Null(plain.WindowLegend);
        Assert.Contains(plain.Columns, c => c.IsScored);

        h.Store.UpdateSettings(s => s with { NightRating = new NightRatingOptions { Windows = [new(20, 23)], IgnoreTwilight = true } });
        h.Nights.Rebuild();
        var detail = h.Nights.Detail!;
        var zone = detail.Night.Window.TimeZone;
        foreach (var column in detail.Columns)
        {
            var hour = Core.Astronomy.NightCalendar.ToInstant(column.Time).InZone(zone).Hour;
            var inside = hour is >= 20 and < 23;
            Assert.Equal(inside, column.IsInWindows);
            Assert.Equal(inside, column.ShowsWindowBar);
            if (column.IsScored) Assert.True(inside);
        }
        Assert.NotNull(detail.WindowLegend);
        Assert.NotNull(detail.TwilightLegend);
        // Each run of framed columns opens and closes once.
        var columns = detail.Columns;
        for (var i = 0; i < columns.Count; i++)
        {
            Assert.Equal(i > 0 && columns[i - 1].IsScored, columns[i].FramedBefore);
            Assert.Equal(i < columns.Count - 1 && columns[i + 1].IsScored, columns[i].FramedAfter);
        }
    }
}
