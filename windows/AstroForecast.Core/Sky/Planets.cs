// windows/AstroForecast.Core/Sky/Planets.cs
//
// Purpose:
//   Planet positions and when each planet is up during a night.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Astronomy;
using AstroForecast.Core.Models;

namespace AstroForecast.Core.Sky;

// Port of Sky/Planets.swift.

/// <summary>The planets the app looks for (the naked-eye ones and the two ice giants).</summary>
public enum Planet
{
    /// <summary>The planets, from the Sun outwards.</summary>
    Mercury, Venus, Mars, Jupiter, Saturn, Uranus, Neptune,
}

/// <summary>Planet positions from JPL's Keplerian elements and their rates (Standish, table 1, 1800–2050).</summary>
public static class Planets
{
    // a, e, I, L, ϖ, Ω and each one's rate per Julian century.
    /// <summary>One planet's orbital elements at J2000 and their rates per Julian century.</summary>
    /// <param name="A">Semi-major axis (AU) and its rate.</param>
    /// <param name="ARate">The semi-major axis's rate, AU per century.</param>
    /// <param name="E">Eccentricity and its rate.</param>
    /// <param name="ERate">The eccentricity's rate per century.</param>
    /// <param name="I">Inclination (degrees) and its rate.</param>
    /// <param name="IRate">The inclination's rate, degrees per century.</param>
    /// <param name="L">Mean longitude (degrees) and its rate.</param>
    /// <param name="LRate">The mean longitude's rate, degrees per century.</param>
    /// <param name="Perihelion">Longitude of perihelion (degrees) and its rate.</param>
    /// <param name="PerihelionRate">The perihelion's rate, degrees per century.</param>
    /// <param name="Node">Longitude of the ascending node (degrees) and its rate.</param>
    /// <param name="NodeRate">The node's rate, degrees per century.</param>
    private readonly record struct Elements(double A, double ARate, double E, double ERate, double I, double IRate,
        double L, double LRate, double Perihelion, double PerihelionRate, double Node, double NodeRate);

    /// <summary>The Earth–Moon barycentre's elements, for the geocentric view.</summary>
    private static readonly Elements Earth = new(1.00000261, 0.00000562, 0.01671123, -0.00004392, -0.00001531, -0.01294668,
        100.46457166, 35999.37244981, 102.93768193, 0.32327364, 0, 0);

    /// <summary>A planet's orbital elements.</summary>
    /// <param name="planet">The planet.</param>
    /// <returns>Its elements and rates.</returns>
    private static Elements Of(Planet planet) => planet switch
    {
        Planet.Mercury => new(0.38709927, 0.00000037, 0.20563593, 0.00001906, 7.00497902, -0.00594749,
            252.25032350, 149472.67411175, 77.45779628, 0.16047689, 48.33076593, -0.12534081),
        Planet.Venus => new(0.72333566, 0.00000390, 0.00677672, -0.00004107, 3.39467605, -0.00078890,
            181.97909950, 58517.81538729, 131.60246718, 0.00268329, 76.67984255, -0.27769418),
        Planet.Mars => new(1.52371034, 0.00001847, 0.09339410, 0.00007882, 1.84969142, -0.00813131,
            -4.55343205, 19140.30268499, -23.94362959, 0.44441088, 49.55953891, -0.29257343),
        Planet.Jupiter => new(5.20288700, -0.00011607, 0.04838624, -0.00013253, 1.30439695, -0.00183714,
            34.39644051, 3034.74612775, 14.72847983, 0.21252668, 100.47390909, 0.20469106),
        Planet.Saturn => new(9.53667594, -0.00125060, 0.05386179, -0.00050991, 2.48599187, 0.00193609,
            49.95424423, 1222.49362201, 92.59887831, -0.41897216, 113.66242448, -0.28867794),
        Planet.Uranus => new(19.18916464, -0.00196176, 0.04725744, -0.00004397, 0.77263783, -0.00242939,
            313.23810451, 428.48202785, 170.95427630, 0.40805281, 74.01692503, 0.04240589),
        _ => new(30.06992276, 0.00026291, 0.00859048, 0.00005105, 1.77004347, 0.00035372,
            -55.12002969, 218.45945325, 44.96476227, -0.32241464, 131.78422574, -0.00508664),
    };

    /// <summary>Heliocentric ecliptic position (J2000 ecliptic and equinox), in AU.</summary>
    /// <param name="el">The orbital elements.</param>
    /// <param name="t">Julian centuries since J2000.0.</param>
    /// <returns>The x, y and z coordinates, AU.</returns>
    private static (double X, double Y, double Z) Heliocentric(Elements el, double t)
    {
        var a = el.A + el.ARate * t;
        var e = el.E + el.ERate * t;
        var i = AstroMath.Radians(el.I + el.IRate * t);
        var l = el.L + el.LRate * t;
        var perihelion = el.Perihelion + el.PerihelionRate * t;
        var nodeDegrees = el.Node + el.NodeRate * t;
        var node = AstroMath.Radians(nodeDegrees);
        var argument = AstroMath.Radians(perihelion - nodeDegrees);
        var meanAnomaly = AstroMath.Normalized(l - perihelion);
        if (meanAnomaly > 180) meanAnomaly -= 360;
        var m = AstroMath.Radians(meanAnomaly);
        var eccentric = m + e * Math.Sin(m);
        for (var k = 0; k < 8; k++)
            eccentric -= (eccentric - e * Math.Sin(eccentric) - m) / (1 - e * Math.Cos(eccentric));
        var xOrbit = a * (Math.Cos(eccentric) - e);
        var yOrbit = a * Math.Sqrt(1 - e * e) * Math.Sin(eccentric);
        double cw = Math.Cos(argument), sw = Math.Sin(argument), cn = Math.Cos(node), sn = Math.Sin(node),
            ci = Math.Cos(i), si = Math.Sin(i);
        return (
            (cw * cn - sw * sn * ci) * xOrbit + (-sw * cn - cw * sn * ci) * yOrbit,
            (cw * sn + sw * cn * ci) * xOrbit + (-sw * sn + cw * cn * ci) * yOrbit,
            sw * si * xOrbit + cw * si * yOrbit);
    }

    /// <summary>Geocentric RA and Dec, referred to the equinox of date (precession in longitude applied).</summary>
    /// <param name="planet">The planet.</param>
    /// <param name="julianDay">The Julian Day.</param>
    /// <returns>Its geocentric right ascension and declination, degrees.</returns>
    public static Equatorial Equatorial(Planet planet, double julianDay)
    {
        var t = AstroMath.Centuries(julianDay);
        var p = Heliocentric(Of(planet), t);
        var e = Heliocentric(Earth, t);
        double x = p.X - e.X, y = p.Y - e.Y, z = p.Z - e.Z;
        var longitude = AstroMath.Degrees(Math.Atan2(y, x)) + 1.396971 * t;
        var latitude = AstroMath.Degrees(Math.Atan2(z, Math.Sqrt(x * x + y * y)));
        return AstroMath.ToEquatorial(longitude, latitude, AstroMath.MeanObliquity(t));
    }

    /// <summary>Altitude in degrees, without refraction. <c>time</c> is Unix seconds.</summary>
    /// <param name="planet">The planet.</param>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="coordinate">The observer.</param>
    /// <returns>The altitude, degrees.</returns>
    public static double Altitude(Planet planet, double time, Coordinate coordinate) =>
        AstroMath.Horizontal(Equatorial(planet, AstroMath.JulianDay(time)), time, coordinate);
}
