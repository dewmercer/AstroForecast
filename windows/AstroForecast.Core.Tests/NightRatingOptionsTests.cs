// windows/AstroForecast.Core.Tests/NightRatingOptionsTests.cs
//
// Purpose:
//   Tests for observation windows, ignoring twilight and scoring by consecutive hours.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;
using AstroForecast.Core.Seeing;
using NodaTime;
using Interval = AstroForecast.Core.Models.Interval;
using L = AstroForecast.Core.Seeing.LimitingFactor;

namespace AstroForecast.Core.Tests;

// Ported from NightRatingOptionsTests.swift.

/// <summary>Tests for Observation window.</summary>
public class ObservationWindowTests
{
    /// <summary>Test: Covers hours from start to before end.</summary>
    [Fact]
    public void CoversHoursFromStartToBeforeEnd()
    {
        var evening = new ObservationWindow(19, 24);
        Assert.Equal(5, evening.Length);
        Assert.Equal([19, 20, 21, 22, 23], Enumerable.Range(0, 24).Where(evening.Contains));
    }

    /// <summary>Test: Wraps past midnight.</summary>
    [Fact]
    public void WrapsPastMidnight()
    {
        var late = new ObservationWindow(22, 2);
        Assert.Equal(4, late.Length);
        Assert.Equal([0, 1, 22, 23], Enumerable.Range(0, 24).Where(late.Contains));
    }

    /// <summary>Test: Equal ends cover the whole day.</summary>
    [Fact]
    public void EqualEndsCoverTheWholeDay()
    {
        Assert.Equal(24, new ObservationWindow(0, 24).Length);
        Assert.Equal(24, new ObservationWindow(18, 18).Length);
    }

    /// <summary>Test: Clamps hours.</summary>
    [Fact]
    public void ClampsHours() => Assert.Equal(new ObservationWindow(0, 24), new ObservationWindow(-3, 30));
}

/// <summary>Tests for Night rating options.</summary>
public class NightRatingOptionsTests
{
    /// <summary>Test: Defaults.</summary>
    [Fact]
    public void Defaults()
    {
        var options = new NightRatingOptions();
        Assert.Empty(options.Windows);
        Assert.False(options.IgnoreTwilight);
        Assert.Equal(1, options.ConsecutiveHours);
    }

    /// <summary>Test: Keeps at most two windows and clamps hours.</summary>
    [Fact]
    public void KeepsAtMostTwoWindowsAndClampsHours()
    {
        var window = new ObservationWindow(19, 24);
        var options = new NightRatingOptions { Windows = [window, window, window], ConsecutiveHours = 40 };
        Assert.Equal(2, options.Windows.Count);
        Assert.Equal(NightRatingOptions.MaximumConsecutiveHours, options.ConsecutiveHours);
        Assert.Equal(1, new NightRatingOptions { ConsecutiveHours = 0 }.ConsecutiveHours);
    }

    /// <summary>Test: Equality compares windows.</summary>
    [Fact]
    public void EqualityComparesWindows()
    {
        Assert.Equal(new NightRatingOptions { Windows = [new(19, 24)] }, new NightRatingOptions { Windows = [new(19, 24)] });
        Assert.NotEqual(new NightRatingOptions { Windows = [new(19, 24)] }, new NightRatingOptions { Windows = [new(19, 23)] });
    }

    /// <summary>Test: Windows use the places zone.</summary>
    [Fact]
    public void WindowsUseThePlacesZone()
    {
        // 1_800_000_000 is 08:00 UTC, 03:00 in New York.
        const double time = 1_800_000_000;
        var options = new NightRatingOptions { Windows = [new(2, 4)] };
        Assert.True(options.IsInWindows(time, DateTimeZoneProviders.Tzdb["America/New_York"]));
        Assert.False(options.IsInWindows(time, DateTimeZone.Utc));
        Assert.True(new NightRatingOptions().IsInWindows(time, DateTimeZone.Utc));
    }

    /// <summary>Test: Splits hours by window.</summary>
    [Fact]
    public void SplitsHoursByWindow()
    {
        var times = Enumerable.Range(0, 12).Select(i => 1_800_000_000 + (10 + i) * 3600.0).ToList();
        var options = new NightRatingOptions { Windows = [new(4, 6), new(22, 1)] };
        var hours = options.HoursByWindow(times, t => t, DateTimeZone.Utc)
            .Select(w => w.Select(t => (int)(t / 3600) % 24).ToList()).ToList();
        Assert.Equal([4, 5], hours[0]);
        Assert.Equal([22, 23, 0], hours[1]);
    }
}

/// <summary>Tests for Best average.</summary>
public class BestAverageTests
{
    /// <summary>An arbitrary base instant, Unix seconds.</summary>
    private const double T0 = 1_800_000_000;

    /// <summary>Hourly ratings from <c>T0</c>, optionally skipping an hour.</summary>
    /// <param name="values">The ratings, 1–5.</param>
    /// <param name="gap">The index before which an hour is skipped, or null for none.</param>
    /// <returns>The hours.</returns>
    private static List<(double Time, Rating Rating)> Hours(int[] values, int? gap = null) =>
        values.Select((v, i) => (T0 + (gap is { } g && i >= g ? i + 1 : i) * 3600.0, (Rating)v)).ToList();

    /// <summary>An interval as hour offsets from <c>T0</c>.</summary>
    /// <param name="interval">The interval.</param>
    /// <returns>[start, end] in hours.</returns>
    private static int[] Span(Interval interval) => [(int)((interval.Start - T0) / 3600), (int)((interval.End - T0) / 3600)];

    /// <summary>Test: Picks the best average run.</summary>
    [Fact]
    public void PicksTheBestAverageRun()
    {
        var result = BestWindow.BestAverage(Hours([2, 4, 3, 4, 5, 2]), 3)!.Value;
        Assert.Equal(Rating.Good, result.Rating);
        Assert.Equal([2, 5], Span(result.Interval));
    }

    /// <summary>Test: Average rounds half up.</summary>
    [Fact]
    public void AverageRoundsHalfUp() => Assert.Equal(Rating.Good, BestWindow.BestAverage(Hours([3, 4]), 2)!.Value.Rating);

    /// <summary>Test: Earliest run wins atie.</summary>
    [Fact]
    public void EarliestRunWinsATie() =>
        Assert.Equal([0, 2], Span(BestWindow.BestAverage(Hours([4, 4, 1, 4, 4]), 2)!.Value.Interval));

    /// <summary>Test: Runs do not cross agap.</summary>
    [Fact]
    public void RunsDoNotCrossAGap()
    {
        Assert.Null(BestWindow.BestAverage(Hours([5, 5, 5, 5], gap: 2), 3));
        Assert.Equal([3, 5], Span(BestWindow.BestAverage(Hours([2, 2, 5, 5], gap: 2), 2)!.Value.Interval));
    }

    /// <summary>Test: Too few hours is null.</summary>
    [Fact]
    public void TooFewHoursIsNull()
    {
        Assert.Null(BestWindow.BestAverage(Hours([5, 5]), 3));
        Assert.Null(BestWindow.BestAverage([], 1));
    }
}

/// <summary>Tests for Night score options.</summary>
public class NightScoreOptionsTests
{
    /// <summary>18:00 UTC.</summary>
    private const double Evening = 1_800_000_000 + 10 * 3600;
    /// <summary>Good seeing, 1–2″.</summary>
    private static readonly SeeingEstimate Seeing = new(Rating.Good, 1, 2, null, null);

    /// <summary>A night's hours from 10:00 UTC with these deep-sky ratings (Excellent unlimited, the others limited by cloud).</summary>
    /// <param name="ratings">The ratings, 1–5.</param>
    /// <param name="sun">The Sun's altitude for each hour index; −30° by default.</param>
    /// <returns>The hours.</returns>
    private static List<HourForecast> Night(int[] ratings, Func<int, double>? sun = null) =>
        ratings.Select((value, i) =>
        {
            var rating = (Rating)value;
            var score = new Score(rating, rating == Rating.Excellent ? L.None : L.Cloud(60));
            var time = Evening + i * 3600.0;
            return new HourForecast(time, Hours.Plain(time), Seeing, Rating.Good, false, sun?.Invoke(i) ?? -30, -10, 0, score, score);
        }).ToList();

    /// <summary>The deep-sky night score with these options, in UTC.</summary>
    /// <param name="hours">The hours.</param>
    /// <param name="options">The scoring options.</param>
    /// <returns>The score.</returns>
    private static NightScore Score(List<HourForecast> hours, NightRatingOptions options) =>
        ForecastBuilder.NightScoreOf(hours, h => h.DeepSky, options, -18, DateTimeZone.Utc);

    /// <summary>The UTC hour of the day of a moment.</summary>
    /// <param name="time">The moment, Unix seconds, or null.</param>
    /// <returns>The hour, or null.</returns>
    private static int? HourOf(double? time) => time is { } t ? (int)(t / 3600) % 24 : null;

    /// <summary>Test: Defaults match the best window.</summary>
    [Fact]
    public void DefaultsMatchTheBestWindow()
    {
        var hours = Night([2, 5, 2, 4, 4, 1]);
        var best = BestWindow.Find(hours.Select(h => (h.Time, h.DeepSky.Rating)).ToList())!.Value;
        var result = Score(hours, new NightRatingOptions());
        Assert.Equal(best.Rating, result.Rating);
        Assert.Equal(best.Interval, result.Window);
    }

    /// <summary>Test: Hours outside the windows are ignored.</summary>
    [Fact]
    public void HoursOutsideTheWindowsAreIgnored()
    {
        var result = Score(Night([5, 5, 1, 1, 1, 1, 1, 4, 4]), new NightRatingOptions { Windows = [new(20, 22), new(1, 3)] });
        Assert.Equal(Rating.Good, result.Rating);
        Assert.Equal(1, HourOf(result.Window?.Start));
        Assert.Equal(3, HourOf(result.Window?.End));
    }

    /// <summary>Test: Consecutive hours score by the best average.</summary>
    [Fact]
    public void ConsecutiveHoursScoreByTheBestAverage()
    {
        var hours = Night([5, 1, 2, 4, 3, 3]);
        Assert.Equal(Rating.Excellent, Score(hours, new NightRatingOptions()).Rating);
        var three = Score(hours, new NightRatingOptions { ConsecutiveHours = 3 });
        Assert.Equal(Rating.Fair, three.Rating);
        Assert.Equal(21, HourOf(three.Window?.Start));
        Assert.Equal(3 * 3600, three.Window?.Duration);
    }

    /// <summary>Test: Awindow shorter than the run is ignored.</summary>
    [Fact]
    public void AWindowShorterThanTheRunIsIgnored()
    {
        var result = Score(Night([5, 5, 1, 1, 3, 3, 3, 3]),
            new NightRatingOptions { Windows = [new(18, 20), new(22, 2)], ConsecutiveHours = 3 });
        Assert.Equal(Rating.Fair, result.Rating);
        Assert.Equal(22, HourOf(result.Window?.Start));
    }

    /// <summary>Test: No run long enough has no score.</summary>
    [Fact]
    public void NoRunLongEnoughHasNoScore() =>
        Assert.Equal(new NightScore(Rating.Bad, null, L.NoObservingWindow),
            Score(Night([5, 5, 5, 5]), new NightRatingOptions { Windows = [new(18, 20)], ConsecutiveHours = 3 }));

    /// <summary>Test: The better window rates the night.</summary>
    [Fact]
    public void TheBetterWindowRatesTheNight()
    {
        var result = Score(Night([3, 3, 1, 1, 1, 1, 4, 4]), new NightRatingOptions { Windows = [new(18, 20), new(0, 2)] });
        Assert.Equal(Rating.Good, result.Rating);
        Assert.Equal(0, HourOf(result.Window?.Start));
        Assert.Equal(2, HourOf(result.Window?.End));
    }

    /// <summary>Test: Adjoining windows are rated apart.</summary>
    [Fact]
    public void AdjoiningWindowsAreRatedApart()
    {
        var hours = Night([5, 5, 5, 5]);
        var windows = new ObservationWindow[] { new(18, 20), new(20, 22) };
        Assert.Equal(L.NoObservingWindow, Score(hours, new NightRatingOptions { Windows = windows, ConsecutiveHours = 3 }).LimitingFactor);
        var one = Score(hours, new NightRatingOptions { Windows = windows });
        Assert.Equal(Rating.Excellent, one.Rating);
        Assert.Equal(18, HourOf(one.Window?.Start));
        Assert.Equal(2 * 3600, one.Window?.Duration);
    }

    /// <summary>Test: Atie goes to the longer window.</summary>
    [Fact]
    public void ATieGoesToTheLongerWindow()
    {
        var result = Score(Night([4, 4, 1, 4, 4, 4]), new NightRatingOptions { Windows = [new(18, 20), new(21, 24)] });
        Assert.Equal(21, HourOf(result.Window?.Start));
        Assert.Equal(3 * 3600, result.Window?.Duration);
    }

    /// <summary>Test: Ignoring twilight leaves twilight hours out.</summary>
    [Fact]
    public void IgnoringTwilightLeavesTwilightHoursOut()
    {
        var hours = Night([3, 3, 2, 3, 3], i => i < 2 ? -14 : -30);
        Assert.Equal(18, HourOf(Score(hours, new NightRatingOptions { ConsecutiveHours = 3 }).Window?.Start));
        var ignored = Score(hours, new NightRatingOptions { IgnoreTwilight = true, ConsecutiveHours = 3 });
        Assert.Equal(Rating.Fair, ignored.Rating);
        Assert.Equal(20, HourOf(ignored.Window?.Start));
    }

    /// <summary>Test: Anight of twilight only is limited by twilight.</summary>
    [Fact]
    public void ANightOfTwilightOnlyIsLimitedByTwilight() =>
        Assert.Equal(new NightScore(Rating.Bad, null, L.Twilight),
            Score(Night([3, 3, 3], _ => -14), new NightRatingOptions { IgnoreTwilight = true }));

    /// <summary>Test: Planets use civil twilight.</summary>
    [Fact]
    public void PlanetsUseCivilTwilight() =>
        Assert.Equal(Rating.Good, ForecastBuilder.NightScoreOf(Night([4, 4, 4], _ => -10), h => h.Planetary,
            new NightRatingOptions { IgnoreTwilight = true }, NightRatingOptions.PlanetaryTwilightAltitude, DateTimeZone.Utc).Rating);
}
