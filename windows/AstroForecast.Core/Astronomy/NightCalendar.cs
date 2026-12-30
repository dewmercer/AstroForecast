// windows/AstroForecast.Core/Astronomy/NightCalendar.cs
//
// Purpose:
//   Splits time into nights at a place and finds each night's dark hours and twilight.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Models;
using NodaTime;
using Interval = AstroForecast.Core.Models.Interval;

namespace AstroForecast.Core.Astronomy;

// Port of Astronomy/NightCalendar.swift. Calendar maths uses NodaTime's bundled tzdb, so the PC's own
// zone data never affects which night an hour belongs to.

/// <summary>How dark a night gets.</summary>
public enum Darkness
{
    /// <summary>The Sun goes below −18°.</summary>
    Astronomical,
    /// <summary>The Sun goes below −12° but not −18°.</summary>
    Nautical,
    /// <summary>The Sun never goes below −12°.</summary>
    None,
}

/// <summary>A noon-to-noon block in the place's time zone, named after its evening.</summary>
/// <param name="EveningDate">Year, month and day of the evening, in <c>timeZone</c>.</param>
/// <param name="Start">Local noon on the evening date.</param>
/// <param name="End">Local noon on the following day.</param>
/// <param name="TimeZone">The place's time zone.</param>
/// <param name="Darkness">How dark the night gets.</param>
/// <param name="DarkInterval">
/// When the Sun is below −18° (<c>.astronomical</c>) or −12° (<c>.nautical</c>); null for <c>.none</c>.
/// </param>
/// <param name="DarkHours">Top-of-hour instants in [start, end) when the Sun is below the horizon.</param>
public sealed record NightWindow(
    LocalDate EveningDate,
    double Start,
    double End,
    DateTimeZone TimeZone,
    Darkness Darkness,
    Interval? DarkInterval,
    IReadOnlyList<double> DarkHours)
{
    /// <summary>
    /// The midnight inside the night, Unix seconds: the start of the following day, in <c>TimeZone</c>. Where the
    /// clocks go forward at midnight, the first moment of that day.
    /// </summary>
    public double Midnight => TimeZone.AtStartOfDay(EveningDate.PlusDays(1)).ToInstant().ToUnixTimeSeconds();

    /// <summary>Whether the night has reached its morning, so it reads "This Morning" rather than "Tonight".</summary>
    /// <param name="now">The current time, Unix seconds.</param>
    /// <returns>True from <c>Midnight</c> until the night ends at noon.</returns>
    public bool IsMorning(double now) => Midnight <= now && now < End;

    /// <inheritdoc/>
    public bool Equals(NightWindow? other) =>
        other is not null && EveningDate == other.EveningDate && Start == other.Start && End == other.End
        && TimeZone.Id == other.TimeZone.Id && Darkness == other.Darkness && DarkInterval == other.DarkInterval
        && DarkHours.SequenceEqual(other.DarkHours);

    /// <inheritdoc/>
    public override int GetHashCode() => HashCode.Combine(EveningDate, Start, End, TimeZone.Id);
}

/// <summary>Builds night windows for a place.</summary>
public static class NightCalendar
{
    /// <summary>The Sun altitude below which a night is astronomically dark, degrees.</summary>
    private const double AstronomicalThreshold = -18.0;
    /// <summary>The Sun altitude below which a night is nautically dark, degrees.</summary>
    private const double NauticalThreshold = -12.0;
    /// <summary>How often the Sun's altitude is sampled: every 10 minutes.</summary>
    private const double SampleStep = 600;
    /// <summary>How closely a threshold crossing is found: within a minute.</summary>
    private const double CrossingPrecision = 60;

    /// <summary>
    /// <c>count</c> consecutive nights, the first being the noon-to-noon block containing <c>now</c>.
    /// </summary>
    /// <param name="now">The current time.</param>
    /// <param name="count">How many nights (a negative count gives none).</param>
    /// <param name="timeZone">The place's time zone.</param>
    /// <param name="coordinate">The place.</param>
    /// <returns>The windows, earliest first.</returns>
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

    /// <summary>
    /// Local noon of the day <c>now</c> falls in, or of the previous day if <c>now</c> is before noon.
    /// </summary>
    /// <param name="now">The current time.</param>
    /// <param name="timeZone">The place's time zone.</param>
    /// <returns>The block's start.</returns>
    private static LocalDateTime NoonStartingBlock(double now, DateTimeZone timeZone)
    {
        var local = ToInstant(now).InZone(timeZone).LocalDateTime;
        var noon = local.Date.At(new LocalTime(12, 0));
        return now < ToUnix(noon.InZoneLeniently(timeZone)) ? noon.PlusDays(-1) : noon;
    }

    /// <summary>
    /// Builds one night window: samples the Sun, classifies the darkness and finds the dark span and hours.
    /// </summary>
    /// <param name="start">The window's start (local noon).</param>
    /// <param name="end">Its end (the next local noon).</param>
    /// <param name="timeZone">The place's time zone.</param>
    /// <param name="coordinate">The place.</param>
    /// <returns>The window.</returns>
    private static NightWindow Night(double start, double end, DateTimeZone timeZone, Coordinate coordinate)
    {
        /// <summary>The Sun's altitude at the place.</summary>
        /// <param name="time">The time, Unix seconds.</param>
        /// <returns>The altitude, degrees (-90 to 90).</returns>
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

    /// <summary>
    /// From the first to the last sample below <c>threshold</c>, each edge refined by bisection; an edge stays at the
    /// window boundary when the Sun is already below the threshold there.
    /// </summary>
    /// <param name="threshold">The Sun altitude that counts as dark, degrees.</param>
    /// <param name="samples">The sampled instants and Sun altitudes, in order.</param>
    /// <param name="end">The window's end.</param>
    /// <param name="altitude">Computes the Sun's altitude at an instant.</param>
    /// <returns>The dark span, or null when no sample is below the threshold.</returns>
    private static Interval? DarkInterval(double threshold, List<(double Time, double Altitude)> samples, double end,
        Func<double, double> altitude)
    {
        var first = samples.FindIndex(s => s.Altitude < threshold);
        var last = samples.FindLastIndex(s => s.Altitude < threshold);
        if (first < 0 || last < 0) return null;
        /// <summary>Whether the Sun is below the threshold.</summary>
        /// <param name="time">The time, Unix seconds.</param>
        /// <returns>True when it is.</returns>
        bool IsDark(double time) => altitude(time) < threshold;

        var darkStart = first == 0 ? samples[0].Time : Crossing(samples[first - 1].Time, samples[first].Time, IsDark);
        var darkEnd = last == samples.Count - 1 ? end : Crossing(samples[last + 1].Time, samples[last].Time, IsDark);
        return new Interval(darkStart, darkEnd);
    }

    /// <summary>Bisects until within <c>CrossingPrecision</c>, returning the dark side.</summary>
    /// <param name="light">An instant before the crossing (not dark).</param>
    /// <param name="dark">An instant after it (dark).</param>
    /// <param name="isDark">Tests whether an instant is dark.</param>
    /// <returns>The crossing, on the dark side.</returns>
    private static double Crossing(double light, double dark, Func<double, bool> isDark)
    {
        while (Math.Abs(dark - light) > CrossingPrecision)
        {
            var middle = (light + dark) / 2;
            if (isDark(middle)) dark = middle; else light = middle;
        }
        return dark;
    }

    /// <summary>A Unix time as a NodaTime instant.</summary>
    /// <param name="unixSeconds">Seconds since 1970.</param>
    /// <returns>The instant, to the tick.</returns>
    public static Instant ToInstant(double unixSeconds) =>
        Instant.FromUnixTimeTicks((long)Math.Round(unixSeconds * NodaConstants.TicksPerSecond));

    /// <summary>A zoned time as Unix seconds.</summary>
    /// <param name="zoned">The zoned time.</param>
    /// <returns>Seconds since 1970.</returns>
    public static double ToUnix(ZonedDateTime zoned) =>
        zoned.ToInstant().ToUnixTimeTicks() / (double)NodaConstants.TicksPerSecond;
}
