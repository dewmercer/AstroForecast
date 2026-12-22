// windows/AstroForecast.Core/Sky/SkyTonight.cs
//
// Purpose:
//   Gathers "What's up" for a night: eclipses, planets, meteor showers and deep-sky objects.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;
using Interval = AstroForecast.Core.Models.Interval;

namespace AstroForecast.Core.Sky;

// Port of Sky/SkyTonight.swift. Times are Unix seconds.

/// <summary>A planet that is well up during a night's dark hours.</summary>
/// <param name="Planet">The planet.</param>
/// <param name="Visible">When it is at least <c>SkyTonight.minimumAltitude</c> up within the dark hours.</param>
/// <param name="HighestAltitude">Its highest altitude in the dark hours, degrees.</param>
/// <param name="HighestAt">When it is highest.</param>
public sealed record PlanetVisibility(Planet Planet, Interval Visible, double HighestAltitude, double HighestAt);

/// <summary>A deep-sky object that climbs well up during a night's dark hours.</summary>
/// <param name="Object">The object.</param>
/// <param name="HighestAltitude">Its highest altitude in the dark hours, degrees.</param>
/// <param name="HighestAt">When it is highest.</param>
public sealed record DeepSkyVisibility(DeepSkyObject Object, double HighestAltitude, double HighestAt);

/// <summary>What's up on a night: planets, deep-sky objects, meteor showers and a lunar eclipse.</summary>
/// <param name="Planets">
/// The planets at least <c>minimumAltitude</c> up during the dark span, with when each is highest.
/// </param>
/// <param name="Showers">The active showers whose radiant climbs well up.</param>
/// <param name="LunarEclipse">A lunar eclipse visible that night, or null.</param>
/// <param name="DeepSkyObjects">The bright deep-sky objects well up in the dark hours, highest first; null when not computed.</param>
public sealed record SkyTonight(IReadOnlyList<PlanetVisibility> Planets, IReadOnlyList<ActiveShower> Showers, LunarEclipse? LunarEclipse,
    IReadOnlyList<DeepSkyVisibility>? DeepSkyObjects = null)
{
    /// <summary>Lower than this altitude in degrees, a planet is lost in murk and buildings.</summary>
    public const double MinimumAltitude = 10;
    /// <summary>The lowest altitude, in degrees, for faint, extended objects, which need more height.</summary>
    public const double DeepSkyMinimumAltitude = 30;
    /// <summary>How many deep-sky objects a night lists at most: the brightest.</summary>
    public const int DeepSkyLimit = 10;

    /// <summary>The brightest catalogue objects well up while it is dark, in the order they are highest.</summary>
    public IReadOnlyList<DeepSkyVisibility> DeepSky => DeepSkyObjects ?? [];

    /// <summary>Works out what's up on a night.</summary>
    /// <param name="window">The night.</param>
    /// <param name="coordinate">The place.</param>
    /// <returns>The night's sky.</returns>
    public static SkyTonight Compute(NightWindow window, Coordinate coordinate) => new(
        PlanetsUp(window, coordinate),
        MeteorShowers.Active(window.EveningDate)
            .Where(s => 90 - Math.Abs(coordinate.Latitude - s.Shower.RadiantDeclination()) >= 20).ToList(),
        Eclipse(window, coordinate),
        DeepSkyUp(window, coordinate));

    /// <summary>The catalogue's objects well up during the dark hours, highest first.</summary>
    /// <param name="window">The night.</param>
    /// <param name="coordinate">The place.</param>
    /// <returns>Each object up, with its highest altitude and when.</returns>
    private static IReadOnlyList<DeepSkyVisibility> DeepSkyUp(NightWindow window, Coordinate coordinate)
    {
        if (window.Darkness == Darkness.None || DarkSpan(window) is not { } span) return [];
        var samples = new List<double>();
        for (var offset = 0.0; offset <= span.Duration; offset += 600) samples.Add(span.Start + offset);
        samples.Add(span.End);
        var visible = new List<DeepSkyVisibility>();
        foreach (var obj in DeepSkyCatalog.Objects)
        {
            var highest = samples.Select(t => (Time: t, Altitude: AstroMath.Horizontal(obj.Position, t, coordinate)))
                .MaxBy(a => a.Altitude);
            if (highest.Altitude >= DeepSkyMinimumAltitude) visible.Add(new DeepSkyVisibility(obj, highest.Altitude, highest.Time));
        }
        return visible.OrderBy(v => v.Object.Magnitude).Take(DeepSkyLimit)
            .OrderBy(v => v.HighestAt).ThenBy(v => v.Object.Id, StringComparer.Ordinal).ToList();
    }

    /// <summary>
    /// The span planets are looked for in: the dark interval, or on a night without one, the hours the Sun is down.
    /// </summary>
    /// <param name="window">The night.</param>
    /// <returns>The span, or null when there is none.</returns>
    private static Interval? DarkSpan(NightWindow window)
    {
        if (window.DarkInterval is { } dark && window.Darkness != Darkness.None) return dark;
        if (window.DarkHours.Count < 2) return null;
        return new Interval(window.DarkHours[0], window.DarkHours[^1]);
    }

    /// <summary>The planets well up during the dark hours, highest first.</summary>
    /// <param name="window">The night.</param>
    /// <param name="coordinate">The place.</param>
    /// <returns>Each planet up, with its highest altitude and when.</returns>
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

    /// <summary>A partial or total eclipse in the night's window while the Moon is above the place's horizon.</summary>
    /// <param name="window">The night.</param>
    /// <param name="coordinate">The place.</param>
    /// <returns>The eclipse, or null.</returns>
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
