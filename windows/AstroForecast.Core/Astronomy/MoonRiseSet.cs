using AstroForecast.Core.Models;

namespace AstroForecast.Core.Astronomy;

// Port of Astronomy/MoonRiseSet.swift.

public enum MoonEventKind { Rise, Set }

/// The Moon rising above or setting below the horizon.
public readonly record struct MoonEvent(MoonEventKind Kind, double Time);

/// The Moon over one night window: up at the start, its rises and sets in order, and how lit it is while up.
public sealed record MoonNight(bool IsUpAtStart, IReadOnlyList<MoonEvent> Events, double? Illumination)
{
    public bool IsUpAllNight => Events.Count == 0 && IsUpAtStart;
    public bool IsDownAllNight => Events.Count == 0 && !IsUpAtStart;

    /// Whether the Moon is up at `time`, from the last event at or before it.
    public bool IsUp(double time)
    {
        MoonEvent? last = null;
        foreach (var e in Events) if (e.Time <= time) last = e;
        return last is null ? IsUpAtStart : last.Value.Kind == MoonEventKind.Rise;
    }

    /// Whether the Moon is up at any moment of `interval`.
    public bool IsUpDuring(Interval interval) =>
        IsUp(interval.Start) || Events.Any(e => e.Time > interval.Start && e.Time < interval.End);

    /// The first event strictly after `time`.
    public MoonEvent? NextEvent(double time)
    {
        foreach (var e in Events) if (e.Time > time) return e;
        return null;
    }

    public bool Equals(MoonNight? other) =>
        other is not null && IsUpAtStart == other.IsUpAtStart && Illumination == other.Illumination
        && Events.SequenceEqual(other.Events);

    public override int GetHashCode() => HashCode.Combine(IsUpAtStart, Events.Count, Illumination);
}

public static partial class Lunar
{
    /// Meeus's h0 for the Moon with π ≈ 0.95°: a geocentric altitude.
    internal static readonly double GeocentricHorizonAltitude = 0.7275 * Parallax - 34.0 / 60;

    /// The altitude of the Moon's centre, as `Altitude` gives it, at rise and set: about −0.83°
    /// (the parallax is already subtracted by `Altitude`, so it is subtracted here too).
    public static readonly double HorizonAltitude =
        GeocentricHorizonAltitude - Parallax * Math.Cos(AstroMath.Radians(GeocentricHorizonAltitude));

    private const double RiseSetSampleStep = 600;
    private const double RiseSetPrecision = 60;

    /// Rises and sets in `interval`: samples every 10 minutes, bisecting each crossing of `HorizonAltitude` to a minute.
    public static MoonNight RiseAndSet(Interval interval, Coordinate coordinate)
    {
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

    /// Bisects to within `RiseSetPrecision`, returning the midpoint.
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
