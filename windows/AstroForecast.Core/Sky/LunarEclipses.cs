using AstroForecast.Core.Astronomy;
using Interval = AstroForecast.Core.Models.Interval;

namespace AstroForecast.Core.Sky;

// Port of Sky/LunarEclipses.swift. Times are Unix seconds.

public enum EclipseKind { Partial, Total }

public sealed record LunarEclipse(EclipseKind Kind, double PartialStart, double Greatest, double PartialEnd, Interval? Totality)
{
    public Interval PartialPhase => new(PartialStart, PartialEnd);
}

/// Umbral (partial and total) lunar eclipses, from the Moon's distance to the centre of Earth's shadow.
public static class LunarEclipses
{
    /// Eclipses whose greatest moment falls in [start, end], in time order.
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

    private static (double Distance, double Umbra, double Moon) Separation(double time)
    {
        var jd = AstroMath.JulianDay(time);
        var moon = Lunar.Position(jd);
        var sun = Solar.Position(jd);
        var shadow = new Equatorial(AstroMath.Normalized(sun.Equatorial.RightAscension + 180), -sun.Equatorial.Declination);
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
        bool Touching(double t) { var s = Separation(t); return s.Distance < s.Umbra + s.Moon; }
        bool Inside(double t) { var s = Separation(t); return s.Distance < s.Umbra - s.Moon; }
        Interval? totality = middle.Distance < middle.Umbra - middle.Moon
            ? new Interval(Boundary(greatest, -1, Inside), Boundary(greatest, 1, Inside))
            : null;
        return new LunarEclipse(totality is null ? EclipseKind.Partial : EclipseKind.Total,
            Boundary(greatest, -1, Touching), greatest, Boundary(greatest, 1, Touching), totality);
    }

    private static double Boundary(double time, double direction, Func<double, bool> condition)
    {
        double inner = time, outer = time;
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
