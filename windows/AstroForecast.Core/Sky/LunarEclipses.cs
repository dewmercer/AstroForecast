// windows/AstroForecast.Core/Sky/LunarEclipses.cs
//
// Purpose:
//   Finds lunar eclipses and their phases.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;
using Interval = AstroForecast.Core.Models.Interval;

namespace AstroForecast.Core.Sky;

// Port of Sky/LunarEclipses.swift. Times are Unix seconds.

/// <summary>Whether the Moon passes partly or wholly into Earth's umbra.</summary>
public enum EclipseKind
{
    /// <summary>The Moon passes partly into the umbra.</summary>
    Partial,
    /// <summary>The Moon passes wholly into the umbra.</summary>
    Total,
}

/// <summary>One umbral lunar eclipse and its contact times.</summary>
/// <param name="Kind">Partial (the Moon partly in the umbra) or total (wholly in it).</param>
/// <param name="PartialStart">When the Moon first and last touches the umbra.</param>
/// <param name="Greatest">The moment of greatest eclipse.</param>
/// <param name="PartialEnd">When the Moon last touches the umbra.</param>
/// <param name="Totality">When the Moon is wholly inside the umbra; null for a partial eclipse.</param>
public sealed record LunarEclipse(EclipseKind Kind, double PartialStart, double Greatest, double PartialEnd, Interval? Totality)
{
    /// <summary>From first to last contact with the umbra.</summary>
    public Interval PartialPhase => new(PartialStart, PartialEnd);
}

/// <summary>
/// Umbral (partial and total) lunar eclipses, from the Moon's distance to the centre of Earth's shadow.
/// </summary>
public static class LunarEclipses
{
    /// <summary>Eclipses whose greatest moment falls in [start, end], in time order.</summary>
    /// <param name="start">The start of the span searched, Unix seconds.</param>
    /// <param name="end">Its end, Unix seconds.</param>
    /// <returns>The eclipses found; empty when there are none.</returns>
    public static IReadOnlyList<LunarEclipse> InRange(double start, double end)
    {
        const double step = 3600;
        var found = new List<LunarEclipse>();
        var previous = (Time: start - step, Distance: Separation(start - step).Distance);
        var current = (Time: start, Distance: Separation(start).Distance);
        while (current.Time <= end)
        {
            var nextTime = current.Time + step;
            var next = Separation(nextTime).Distance;
            if (current.Distance <= previous.Distance && current.Distance < next && current.Distance < 2
                && Find(previous.Time, nextTime) is { } eclipse && eclipse.Greatest >= start && eclipse.Greatest <= end)
                found.Add(eclipse);
            previous = current;
            current = (nextTime, next);
        }
        return found;
    }

    /// <summary>
    /// The Moon's distance from the shadow's centre, and the umbra's and the Moon's radii, in degrees.
    /// </summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <returns>The distance and the two radii, in degrees.</returns>
    private static (double Distance, double Umbra, double Moon) Separation(double time)
    {
        var jd = AstroMath.JulianDay(time);
        var moon = Lunar.Position(jd);
        var sun = Solar.Position(jd);
        var shadow = new Equatorial(AstroMath.Normalized(sun.Equatorial.RightAscension + 180), -sun.Equatorial.Declination);
        /// <summary>Degrees to radians.</summary>
        /// <param name="d">The angle, degrees.</param>
        /// <returns>The angle, radians.</returns>
        static double R(double d) => AstroMath.Radians(d);
        var cosine = Math.Sin(R(moon.Equatorial.Declination)) * Math.Sin(R(shadow.Declination))
            + Math.Cos(R(moon.Equatorial.Declination)) * Math.Cos(R(shadow.Declination))
            * Math.Cos(R(moon.Equatorial.RightAscension - shadow.RightAscension));
        var distance = AstroMath.Degrees(Math.Acos(Math.Clamp(cosine, -1, 1)));
        var moonParallax = AstroMath.Degrees(Math.Asin(6378.14 / moon.Distance));
        var sunParallax = 8.794 / 3600 / sun.Distance;
        var sunRadius = 959.63 / 3600 / sun.Distance;
        var umbra = 1.02 * (moonParallax + sunParallax - sunRadius);
        return (distance, umbra, 0.272481 * moonParallax);
    }

    /// <summary>Finds the eclipse (if any) around a minimum of the Moon's distance from the shadow's centre.</summary>
    /// <param name="start">Before the minimum, Unix seconds.</param>
    /// <param name="end">After the minimum, Unix seconds.</param>
    /// <returns>The eclipse with its contact times, or null when the Moon misses the umbra.</returns>
    private static LunarEclipse? Find(double start, double end)
    {
        double a = start, b = end, ratio = (Math.Sqrt(5.0) - 1) / 2;
        while (b - a > 10)
        {
            double c = b - ratio * (b - a), d = a + ratio * (b - a);
            if (Separation(c).Distance < Separation(d).Distance) b = d; else a = c;
        }
        var greatest = (a + b) / 2;
        var middle = Separation(greatest);
        if (middle.Distance >= middle.Umbra + middle.Moon) return null;
        /// <summary>Whether any of the Moon is in the umbra.</summary>
        /// <param name="t">The time, Unix seconds.</param>
        /// <returns>True when it is.</returns>
        bool Touching(double t) { var s = Separation(t); return s.Distance < s.Umbra + s.Moon; }
        /// <summary>Whether all of the Moon is in the umbra.</summary>
        /// <param name="t">The time, Unix seconds.</param>
        /// <returns>True when it is.</returns>
        bool Inside(double t) { var s = Separation(t); return s.Distance < s.Umbra - s.Moon; }
        Interval? totality = middle.Distance < middle.Umbra - middle.Moon
            ? new Interval(Boundary(greatest, -1, Inside), Boundary(greatest, 1, Inside))
            : null;
        return new LunarEclipse(totality is null ? EclipseKind.Partial : EclipseKind.Total,
            Boundary(greatest, -1, Touching), greatest, Boundary(greatest, 1, Touching), totality);
    }

    /// <summary>
    /// The last moment, stepping from <c>time</c> in <c>direction</c>, at which <c>condition</c> still holds (to a few
    /// seconds).
    /// </summary>
    /// <param name="time">The moment to step from, Unix seconds.</param>
    /// <param name="direction">−1 to step back in time, +1 forward.</param>
    /// <param name="condition">The test that must hold.</param>
    /// <returns>The last instant at which it holds.</returns>
    private static double Boundary(double time, double direction, Func<double, bool> condition)
    {
        double inner, outer = time;
        do
        {
            inner = outer;
            outer += direction * 15 * 60;
        } while (condition(outer));
        while (Math.Abs(outer - inner) > 5)
        {
            var middle = (inner + outer) / 2;
            if (condition(middle)) inner = middle; else outer = middle;
        }
        return inner;
    }
}
