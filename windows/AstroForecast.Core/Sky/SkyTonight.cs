using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;
using Interval = AstroForecast.Core.Models.Interval;

namespace AstroForecast.Core.Sky;

// Port of Sky/SkyTonight.swift. Times are Unix seconds.

public sealed record PlanetVisibility(Planet Planet, Interval Visible, double HighestAltitude, double HighestAt);

/// What's up on a night: planets, meteor showers and a lunar eclipse.
public sealed record SkyTonight(IReadOnlyList<PlanetVisibility> Planets, IReadOnlyList<ActiveShower> Showers, LunarEclipse? LunarEclipse)
{
    /// Lower than this, a planet is lost in murk and buildings.
    public const double MinimumAltitude = 10;

    public static SkyTonight Compute(NightWindow window, Coordinate coordinate) => new(
        PlanetsUp(window, coordinate),
        MeteorShowers.Active(window.EveningDate)
            .Where(s => 90 - Math.Abs(coordinate.Latitude - s.Shower.RadiantDeclination()) >= 20).ToList(),
        Eclipse(window, coordinate));

    private static Interval? DarkSpan(NightWindow window)
    {
        if (window.DarkInterval is { } dark && window.Darkness != Darkness.None) return dark;
        if (window.DarkHours.Count < 2) return null;
        return new Interval(window.DarkHours[0], window.DarkHours[^1]);
    }

    private static IReadOnlyList<PlanetVisibility> PlanetsUp(NightWindow window, Coordinate coordinate)
    {
        if (DarkSpan(window) is not { } span) return [];
        var samples = new List<double>();
        for (var offset = 0.0; offset <= span.Duration; offset += 600) samples.Add(span.Start + offset);
        samples.Add(span.End);
        var result = new List<PlanetVisibility>();
        foreach (var planet in Enum.GetValues<Planet>())
        {
            var altitudes = samples.Select(t => (Time: t, Altitude: Sky.Planets.Altitude(planet, t, coordinate))).ToList();
            var up = altitudes.Where(a => a.Altitude >= MinimumAltitude).ToList();
            if (up.Count == 0) continue;
            var highest = altitudes.MaxBy(a => a.Altitude);
            result.Add(new PlanetVisibility(planet, new Interval(up[0].Time, up[^1].Time), highest.Altitude, highest.Time));
        }
        return result.OrderBy(p => p.HighestAt).ToList();
    }

    private static LunarEclipse? Eclipse(NightWindow window, Coordinate coordinate)
    {
        foreach (var eclipse in LunarEclipses.InRange(window.Start - 6 * 3600, window.End + 6 * 3600))
        {
            double start = Math.Max(eclipse.PartialStart, window.Start), end = Math.Min(eclipse.PartialEnd, window.End);
            if (start > end) continue;
            for (var t = start; t <= end; t += 300)
                if (Lunar.Altitude(t, coordinate) > 0) return eclipse;
        }
        return null;
    }
}
