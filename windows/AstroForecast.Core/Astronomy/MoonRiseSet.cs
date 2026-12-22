// windows/AstroForecast.Core/Astronomy/MoonRiseSet.cs
//
// Purpose:
//   Moonrise and moonset over a night, and the Moon's state while it is dark.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Models;

namespace AstroForecast.Core.Astronomy;

// Port of Astronomy/MoonRiseSet.swift.

/// <summary>Whether the Moon rises or sets.</summary>
public enum MoonEventKind
{
    /// <summary>The Moon rises.</summary>
    Rise,
    /// <summary>The Moon sets.</summary>
    Set,
}

/// <summary>The Moon rising above or setting below the horizon.</summary>
/// <param name="Kind">Rise or set.</param>
/// <param name="Time">When it happens.</param>
public readonly record struct MoonEvent(MoonEventKind Kind, double Time);

/// <summary>
/// The Moon over one night window: up at the start, its rises and sets in order, and how lit it is while up.
/// </summary>
/// <param name="IsUpAtStart">Whether the Moon is above the horizon at the start of the window.</param>
/// <param name="Events">Rises and sets inside the window, in time order (0, 1 or 2 at most latitudes).</param>
/// <param name="Illumination">
/// Mean illuminated fraction, 0...1, while the Moon is above the horizon in the window; null when it never is.
/// </param>
public sealed record MoonNight(bool IsUpAtStart, IReadOnlyList<MoonEvent> Events, double? Illumination)
{
    /// <summary>Up for the whole window: no events and up at the start.</summary>
    public bool IsUpAllNight => Events.Count == 0 && IsUpAtStart;
    /// <summary>Below the horizon for the whole window.</summary>
    public bool IsDownAllNight => Events.Count == 0 && !IsUpAtStart;

    /// <summary>Whether the Moon is up at <c>time</c>, from the last event at or before it.</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <returns>True when the Moon is up.</returns>
    public bool IsUp(double time)
    {
        MoonEvent? last = null;
        foreach (var e in Events) if (e.Time <= time) last = e;
        return last is null ? IsUpAtStart : last.Value.Kind == MoonEventKind.Rise;
    }

    /// <summary>Whether the Moon is up at any moment of <c>interval</c>.</summary>
    /// <param name="interval">The span.</param>
    /// <returns>True when it is.</returns>
    public bool IsUpDuring(Interval interval) =>
        IsUp(interval.Start) || Events.Any(e => e.Time > interval.Start && e.Time < interval.End);

    /// <summary>The first event strictly after <c>time</c>.</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <returns>The next rise or set, or null.</returns>
    public MoonEvent? NextEvent(double time)
    {
        foreach (var e in Events) if (e.Time > time) return e;
        return null;
    }

    /// <inheritdoc/>
    public bool Equals(MoonNight? other) =>
        other is not null && IsUpAtStart == other.IsUpAtStart && Illumination == other.Illumination
        && Events.SequenceEqual(other.Events);

    /// <inheritdoc/>
    public override int GetHashCode() => HashCode.Combine(IsUpAtStart, Events.Count, Illumination);
}

/// <summary>Apparent position (Meeus ch. 47) and illuminated fraction (Meeus ch. 48) of the Moon.</summary>
public static partial class Lunar
{
    /// <summary>Meeus's h0 for the Moon with π ≈ 0.95°: a geocentric altitude.</summary>
    internal static readonly double GeocentricHorizonAltitude = 0.7275 * Parallax - 34.0 / 60;

    /// <summary>
    /// The altitude of the Moon's centre, as <c>Altitude</c> gives it, at rise and set: about −0.83° (the parallax is
    /// already subtracted by <c>Altitude</c>, so it is subtracted here too).
    /// </summary>
    public static readonly double HorizonAltitude =
        GeocentricHorizonAltitude - Parallax * Math.Cos(AstroMath.Radians(GeocentricHorizonAltitude));

    /// <summary>How often the altitude is sampled: every 10 minutes.</summary>
    private const double RiseSetSampleStep = 600;
    /// <summary>How closely each crossing is found: within a minute.</summary>
    private const double RiseSetPrecision = 60;

    /// <summary>
    /// Rises and sets in <c>interval</c>: samples every 10 minutes, bisecting each crossing of <c>HorizonAltitude</c>
    /// to a minute.
    /// </summary>
    /// <param name="interval">The night window.</param>
    /// <param name="coordinate">The observer.</param>
    /// <returns>The Moon over the window.</returns>
    public static MoonNight RiseAndSet(Interval interval, Coordinate coordinate)
    {
        /// <summary>Whether the Moon is above the horizon.</summary>
        /// <param name="time">The time, Unix seconds.</param>
        /// <returns>True when it is up.</returns>
        bool IsUp(double time) => Altitude(time, coordinate) > HorizonAltitude;
        var times = new List<double>();
        for (var time = interval.Start; time < interval.End; time += RiseSetSampleStep) times.Add(time);
        times.Add(interval.End);
        var samples = times.Select(time => (Time: time, Up: IsUp(time))).ToList();

        var events = new List<MoonEvent>();
        for (var i = 1; i < samples.Count; i++)
        {
            var (before, after) = (samples[i - 1], samples[i]);
            if (before.Up == after.Up) continue;
            var time = Crossing(before.Time, after.Time, before.Up, IsUp);
            events.Add(new MoonEvent(after.Up ? MoonEventKind.Rise : MoonEventKind.Set, time));
        }

        var upTimes = samples.Where(s => s.Up).Select(s => s.Time).ToList();
        double? illumination = upTimes.Count == 0 ? null : upTimes.Select(Illumination).Aggregate(0.0, (a, b) => a + b) / upTimes.Count;
        return new MoonNight(samples.Count > 0 && samples[0].Up, events, illumination);
    }

    /// <summary>Bisects to within <c>RiseSetPrecision</c>, returning the midpoint.</summary>
    /// <param name="start">An instant on one side of the crossing.</param>
    /// <param name="end">An instant on the other side.</param>
    /// <param name="wasUp">Whether the Moon is up at <c>start</c>.</param>
    /// <param name="isUp">Tests whether the Moon is up at an instant.</param>
    /// <returns>The crossing time.</returns>
    private static double Crossing(double start, double end, bool wasUp, Func<double, bool> isUp)
    {
        double before = start, after = end;
        while (after - before > RiseSetPrecision)
        {
            var middle = before + (after - before) / 2;
            if (isUp(middle) == wasUp) before = middle; else after = middle;
        }
        return before + (after - before) / 2;
    }
}
