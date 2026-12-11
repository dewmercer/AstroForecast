using AstroForecast.Core.Models;
using NodaTime;
using Interval = AstroForecast.Core.Models.Interval;

namespace AstroForecast.Core.Astronomy;

// Port of Astronomy/NightCalendar.swift. Calendar maths uses NodaTime's bundled tzdb, so the PC's own
// zone data never affects which night an hour belongs to.

/// How dark a night gets.
public enum Darkness
{
    /// The Sun goes below −18°.
    Astronomical,
    /// The Sun goes below −12° but not −18°.
    Nautical,
    /// The Sun never goes below −12°.
    None,
}

/// A noon-to-noon block in the place's time zone, named after its evening.
public sealed record NightWindow(
    LocalDate EveningDate,
    double Start,
    double End,
    DateTimeZone TimeZone,
    Darkness Darkness,
    Interval? DarkInterval,
    IReadOnlyList<double> DarkHours)
{
    public bool Equals(NightWindow? other) =>
        other is not null && EveningDate == other.EveningDate && Start == other.Start && End == other.End
        && TimeZone.Id == other.TimeZone.Id && Darkness == other.Darkness && DarkInterval == other.DarkInterval
        && DarkHours.SequenceEqual(other.DarkHours);

    public override int GetHashCode() => HashCode.Combine(EveningDate, Start, End, TimeZone.Id);
}

public static class NightCalendar
{
    private const double AstronomicalThreshold = -18.0;
    private const double NauticalThreshold = -12.0;
    private const double SampleStep = 600;
    private const double CrossingPrecision = 60;

    /// `count` consecutive nights, the first being the noon-to-noon block containing `now`.
    public static IReadOnlyList<NightWindow> Nights(double now, int count, DateTimeZone timeZone, Coordinate coordinate)
    {
        var firstNoon = NoonStartingBlock(now, timeZone);
        var boundaries = Enumerable.Range(0, Math.Max(count, 0) + 1)
            .Select(day => ToUnix(firstNoon.PlusDays(day).InZoneLeniently(timeZone)))
            .ToList();
        var nights = new List<NightWindow>();
        for (var i = 1; i < boundaries.Count; i++)
            nights.Add(Night(boundaries[i - 1], boundaries[i], timeZone, coordinate));
        return nights;
    }

    /// Local noon of the day `now` falls in, or of the previous day if `now` is before noon.
    private static LocalDateTime NoonStartingBlock(double now, DateTimeZone timeZone)
    {
        var local = ToInstant(now).InZone(timeZone).LocalDateTime;
        var noon = local.Date.At(new LocalTime(12, 0));
        return now < ToUnix(noon.InZoneLeniently(timeZone)) ? noon.PlusDays(-1) : noon;
    }

    private static NightWindow Night(double start, double end, DateTimeZone timeZone, Coordinate coordinate)
    {
        double Altitude(double time) => Solar.Altitude(time, coordinate);
        var samples = new List<(double Time, double Altitude)>();
        for (var time = start; time < end; time += SampleStep) samples.Add((time, Altitude(time)));
        var lowest = samples.Count == 0 ? 0 : samples.Min(s => s.Altitude);

        Darkness darkness;
        double? threshold;
        if (lowest < AstronomicalThreshold) (darkness, threshold) = (Darkness.Astronomical, AstronomicalThreshold);
        else if (lowest < NauticalThreshold) (darkness, threshold) = (Darkness.Nautical, NauticalThreshold);
        else (darkness, threshold) = (Darkness.None, null);

        var darkHours = new List<double>();
        for (var time = start; time < end; time += 3600)
            if (Altitude(time) < 0) darkHours.Add(time);

        return new NightWindow(
            ToInstant(start).InZone(timeZone).Date,
            start,
            end,
            timeZone,
            darkness,
            threshold is { } t ? DarkInterval(t, samples, end, Altitude) : null,
            darkHours);
    }

    /// From the first to the last sample below `threshold`, each edge refined by bisection; an edge stays at
    /// the window boundary when the Sun is already below the threshold there.
    private static Interval? DarkInterval(double threshold, List<(double Time, double Altitude)> samples, double end,
        Func<double, double> altitude)
    {
        var first = samples.FindIndex(s => s.Altitude < threshold);
        var last = samples.FindLastIndex(s => s.Altitude < threshold);
        if (first < 0 || last < 0) return null;
        bool IsDark(double time) => altitude(time) < threshold;

        var darkStart = first == 0 ? samples[0].Time : Crossing(samples[first - 1].Time, samples[first].Time, IsDark);
        var darkEnd = last == samples.Count - 1 ? end : Crossing(samples[last + 1].Time, samples[last].Time, IsDark);
        return new Interval(darkStart, darkEnd);
    }

    /// Bisects until within `CrossingPrecision`, returning the dark side.
    private static double Crossing(double light, double dark, Func<double, bool> isDark)
    {
        while (Math.Abs(dark - light) > CrossingPrecision)
        {
            var middle = (light + dark) / 2;
            if (isDark(middle)) dark = middle; else light = middle;
        }
        return dark;
    }

    public static Instant ToInstant(double unixSeconds) =>
        Instant.FromUnixTimeTicks((long)Math.Round(unixSeconds * NodaConstants.TicksPerSecond));

    public static double ToUnix(ZonedDateTime zoned) =>
        zoned.ToInstant().ToUnixTimeTicks() / (double)NodaConstants.TicksPerSecond;
}
