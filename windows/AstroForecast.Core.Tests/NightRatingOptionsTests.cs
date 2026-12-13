using AstroForecast.Core.Forecast;
using AstroForecast.Core.Models;
using AstroForecast.Core.Seeing;
using NodaTime;
using Interval = AstroForecast.Core.Models.Interval;
using L = AstroForecast.Core.Seeing.LimitingFactor;

namespace AstroForecast.Core.Tests;

// Ported from NightRatingOptionsTests.swift.

public class ObservationWindowTests
{
    [Fact]
    public void CoversHoursFromStartToBeforeEnd()
    {
        var evening = new ObservationWindow(19, 24);
        Assert.Equal(5, evening.Length);
        Assert.Equal([19, 20, 21, 22, 23], Enumerable.Range(0, 24).Where(evening.Contains));
    }

    [Fact]
    public void WrapsPastMidnight()
    {
        var late = new ObservationWindow(22, 2);
        Assert.Equal(4, late.Length);
        Assert.Equal([0, 1, 22, 23], Enumerable.Range(0, 24).Where(late.Contains));
    }

    [Fact]
    public void EqualEndsCoverTheWholeDay()
    {
        Assert.Equal(24, new ObservationWindow(0, 24).Length);
        Assert.Equal(24, new ObservationWindow(18, 18).Length);
    }

    [Fact]
    public void ClampsHours() => Assert.Equal(new ObservationWindow(0, 24), new ObservationWindow(-3, 30));
}

public class NightRatingOptionsTests
{
    [Fact]
    public void Defaults()
    {
        var options = new NightRatingOptions();
        Assert.Empty(options.Windows);
        Assert.False(options.IgnoreTwilight);
        Assert.Equal(1, options.ConsecutiveHours);
    }

    [Fact]
    public void KeepsAtMostTwoWindowsAndClampsHours()
    {
        var window = new ObservationWindow(19, 24);
        var options = new NightRatingOptions { Windows = [window, window, window], ConsecutiveHours = 40 };
        Assert.Equal(2, options.Windows.Count);
        Assert.Equal(NightRatingOptions.MaximumConsecutiveHours, options.ConsecutiveHours);
        Assert.Equal(1, new NightRatingOptions { ConsecutiveHours = 0 }.ConsecutiveHours);
    }

    [Fact]
    public void EqualityComparesWindows()
    {
        Assert.Equal(new NightRatingOptions { Windows = [new(19, 24)] }, new NightRatingOptions { Windows = [new(19, 24)] });
        Assert.NotEqual(new NightRatingOptions { Windows = [new(19, 24)] }, new NightRatingOptions { Windows = [new(19, 23)] });
    }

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

public class BestAverageTests
{
    private const double T0 = 1_800_000_000;

    private static List<(double Time, Rating Rating)> Hours(int[] values, int? gap = null) =>
        values.Select((v, i) => (T0 + (gap is { } g && i >= g ? i + 1 : i) * 3600.0, (Rating)v)).ToList();

    private static int[] Span(Interval interval) => [(int)((interval.Start - T0) / 3600), (int)((interval.End - T0) / 3600)];

    [Fact]
    public void PicksTheBestAverageRun()
    {
        var result = BestWindow.BestAverage(Hours([2, 4, 3, 4, 5, 2]), 3)!.Value;
        Assert.Equal(Rating.Good, result.Rating);
        Assert.Equal([2, 5], Span(result.Interval));
    }

    [Fact]
    public void AverageRoundsHalfUp() => Assert.Equal(Rating.Good, BestWindow.BestAverage(Hours([3, 4]), 2)!.Value.Rating);

    [Fact]
    public void EarliestRunWinsATie() =>
        Assert.Equal([0, 2], Span(BestWindow.BestAverage(Hours([4, 4, 1, 4, 4]), 2)!.Value.Interval));

    [Fact]
    public void RunsDoNotCrossAGap()
    {
        Assert.Null(BestWindow.BestAverage(Hours([5, 5, 5, 5], gap: 2), 3));
        Assert.Equal([3, 5], Span(BestWindow.BestAverage(Hours([2, 2, 5, 5], gap: 2), 2)!.Value.Interval));
    }

    [Fact]
    public void TooFewHoursIsNull()
    {
        Assert.Null(BestWindow.BestAverage(Hours([5, 5]), 3));
        Assert.Null(BestWindow.BestAverage([], 1));
    }
}

public class NightScoreOptionsTests
{
    /// 18:00 UTC.
    private const double Evening = 1_800_000_000 + 10 * 3600;
    private static readonly SeeingEstimate Seeing = new(Rating.Good, 1, 2, null, null);

    private static List<HourForecast> Night(int[] ratings, Func<int, double>? sun = null) =>
        ratings.Select((value, i) =>
        {
            var rating = (Rating)value;
            var score = new Score(rating, rating == Rating.Excellent ? L.None : L.Cloud(60));
            var time = Evening + i * 3600.0;
            return new HourForecast(time, Hours.Plain(time), Seeing, Rating.Good, false, sun?.Invoke(i) ?? -30, -10, 0, score, score);
        }).ToList();

    private static NightScore Score(List<HourForecast> hours, NightRatingOptions options) =>
        ForecastBuilder.NightScoreOf(hours, h => h.DeepSky, options, -18, DateTimeZone.Utc);

    private static int? HourOf(double? time) => time is { } t ? (int)(t / 3600) % 24 : null;

    [Fact]
    public void DefaultsMatchTheBestWindow()
    {
        var hours = Night([2, 5, 2, 4, 4, 1]);
        var best = BestWindow.Find(hours.Select(h => (h.Time, h.DeepSky.Rating)).ToList())!.Value;
        var result = Score(hours, new NightRatingOptions());
        Assert.Equal(best.Rating, result.Rating);
        Assert.Equal(best.Interval, result.Window);
    }

    [Fact]
    public void HoursOutsideTheWindowsAreIgnored()
    {
        var result = Score(Night([5, 5, 1, 1, 1, 1, 1, 4, 4]), new NightRatingOptions { Windows = [new(20, 22), new(1, 3)] });
        Assert.Equal(Rating.Good, result.Rating);
        Assert.Equal(1, HourOf(result.Window?.Start));
        Assert.Equal(3, HourOf(result.Window?.End));
    }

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

    [Fact]
    public void AWindowShorterThanTheRunIsIgnored()
    {
        var result = Score(Night([5, 5, 1, 1, 3, 3, 3, 3]),
            new NightRatingOptions { Windows = [new(18, 20), new(22, 2)], ConsecutiveHours = 3 });
        Assert.Equal(Rating.Fair, result.Rating);
        Assert.Equal(22, HourOf(result.Window?.Start));
    }

    [Fact]
    public void NoRunLongEnoughHasNoScore() =>
        Assert.Equal(new NightScore(Rating.Bad, null, L.NoObservingWindow),
            Score(Night([5, 5, 5, 5]), new NightRatingOptions { Windows = [new(18, 20)], ConsecutiveHours = 3 }));

    [Fact]
    public void TheBetterWindowRatesTheNight()
    {
        var result = Score(Night([3, 3, 1, 1, 1, 1, 4, 4]), new NightRatingOptions { Windows = [new(18, 20), new(0, 2)] });
        Assert.Equal(Rating.Good, result.Rating);
        Assert.Equal(0, HourOf(result.Window?.Start));
        Assert.Equal(2, HourOf(result.Window?.End));
    }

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

    [Fact]
    public void ATieGoesToTheLongerWindow()
    {
        var result = Score(Night([4, 4, 1, 4, 4, 4]), new NightRatingOptions { Windows = [new(18, 20), new(21, 24)] });
        Assert.Equal(21, HourOf(result.Window?.Start));
        Assert.Equal(3 * 3600, result.Window?.Duration);
    }

    [Fact]
    public void IgnoringTwilightLeavesTwilightHoursOut()
    {
        var hours = Night([3, 3, 2, 3, 3], i => i < 2 ? -14 : -30);
        Assert.Equal(18, HourOf(Score(hours, new NightRatingOptions { ConsecutiveHours = 3 }).Window?.Start));
        var ignored = Score(hours, new NightRatingOptions { IgnoreTwilight = true, ConsecutiveHours = 3 });
        Assert.Equal(Rating.Fair, ignored.Rating);
        Assert.Equal(20, HourOf(ignored.Window?.Start));
    }

    [Fact]
    public void ANightOfTwilightOnlyIsLimitedByTwilight() =>
        Assert.Equal(new NightScore(Rating.Bad, null, L.Twilight),
            Score(Night([3, 3, 3], _ => -14), new NightRatingOptions { IgnoreTwilight = true }));

    [Fact]
    public void PlanetsUseCivilTwilight() =>
        Assert.Equal(Rating.Good, ForecastBuilder.NightScoreOf(Night([4, 4, 4], _ => -10), h => h.Planetary,
            new NightRatingOptions { IgnoreTwilight = true }, NightRatingOptions.PlanetaryTwilightAltitude, DateTimeZone.Utc).Rating);
}
