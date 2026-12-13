// windows/AstroForecast.Core/Astronomy/AstroMath.cs
//
// Purpose:
//   Shared astronomy maths: Julian days, sidereal time, coordinate conversions and the Sun's position
//   (Meeus).
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Models;

namespace AstroForecast.Core.Astronomy;

// Ports of Astronomy/{AstroMath,Solar}.swift (Meeus, Astronomical Algorithms, 2nd ed.; ΔT ignored).

/// <summary>Geocentric equatorial coordinates, in degrees.</summary>
/// <param name="RightAscension">Right ascension, degrees.</param>
/// <param name="Declination">Declination, degrees.</param>
public readonly record struct Equatorial(double RightAscension, double Declination);

/// <summary>
/// Shared helpers from Meeus, *Astronomical Algorithms* (2nd ed.). ΔT is ignored throughout: UT is used where Meeus
/// asks for TD.
/// </summary>
public static class AstroMath
{
    /// <summary>The Julian Day of 1970-01-01 00:00 UTC.</summary>
    private const double UnixEpochJulianDay = 2440587.5;
    /// <summary>The Julian Day of the J2000.0 epoch (2000-01-01 12:00 TT).</summary>
    internal const double J2000 = 2451545.0;

    /// <summary>Julian Day of an instant (Meeus ch. 7).</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <returns>Its Julian Day.</returns>
    public static double JulianDay(double time) => time / 86400 + UnixEpochJulianDay;

    /// <summary>
    /// Altitude in degrees of <c>position</c> seen from <c>coordinate</c> at <c>time</c>, without refraction or
    /// parallax (Meeus 13.6).
    /// </summary>
    /// <param name="position">The body's equatorial position.</param>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="coordinate">The observer.</param>
    /// <returns>The altitude, degrees.</returns>
    public static double Horizontal(Equatorial position, double time, Coordinate coordinate)
    {
        var hourAngle = GreenwichMeanSiderealTime(JulianDay(time)) + coordinate.Longitude - position.RightAscension;
        var latitude = Radians(coordinate.Latitude);
        var declination = Radians(position.Declination);
        var sinAltitude = Math.Sin(latitude) * Math.Sin(declination)
            + Math.Cos(latitude) * Math.Cos(declination) * Math.Cos(Radians(hourAngle));
        return Degrees(Math.Asin(Math.Min(1, Math.Max(-1, sinAltitude))));
    }

    /// <summary>Julian centuries since J2000.0.</summary>
    /// <param name="julianDay">The Julian Day.</param>
    /// <returns>Julian centuries since J2000.0.</returns>
    internal static double Centuries(double julianDay) => (julianDay - J2000) / 36525;

    /// <summary>Mean sidereal time at Greenwich, degrees (Meeus 12.4).</summary>
    /// <param name="julianDay">The Julian Day.</param>
    /// <returns>The sidereal time, degrees in [0, 360).</returns>
    internal static double GreenwichMeanSiderealTime(double julianDay)
    {
        var t = Centuries(julianDay);
        return Normalized(280.46061837 + 360.98564736629 * (julianDay - J2000)
            + 0.000387933 * t * t - t * t * t / 38_710_000);
    }

    /// <summary>Nutation in longitude and obliquity, degrees (Meeus ch. 22, 0.5″).</summary>
    /// <param name="t">Julian centuries since J2000.0.</param>
    /// <returns>The nutation in longitude and in obliquity, degrees.</returns>
    internal static (double Longitude, double Obliquity) Nutation(double t)
    {
        var node = Radians(125.04452 - 1934.136261 * t);
        var sunLongitude = Radians(280.4665 + 36000.7698 * t);
        var moonLongitude = Radians(218.3165 + 481267.8813 * t);
        var longitude = -17.20 * Math.Sin(node) - 1.32 * Math.Sin(2 * sunLongitude)
            - 0.23 * Math.Sin(2 * moonLongitude) + 0.21 * Math.Sin(2 * node);
        var obliquity = 9.20 * Math.Cos(node) + 0.57 * Math.Cos(2 * sunLongitude)
            + 0.10 * Math.Cos(2 * moonLongitude) - 0.09 * Math.Cos(2 * node);
        return (longitude / 3600, obliquity / 3600);
    }

    /// <summary>Mean obliquity of the ecliptic, degrees (Meeus 22.2).</summary>
    /// <param name="t">Julian centuries since J2000.0.</param>
    /// <returns>The mean obliquity, degrees.</returns>
    internal static double MeanObliquity(double t) =>
        23 + 26 / 60.0 + (21.448 - 46.8150 * t - 0.00059 * t * t + 0.001813 * t * t * t) / 3600;

    /// <summary>Apparent ecliptic to equatorial coordinates (Meeus 13.3 and 13.4).</summary>
    /// <param name="longitude">Ecliptic longitude, degrees.</param>
    /// <param name="latitude">Ecliptic latitude, degrees.</param>
    /// <param name="obliquity">The obliquity of the ecliptic, degrees.</param>
    /// <returns>The right ascension and declination, degrees.</returns>
    internal static Equatorial ToEquatorial(double longitude, double latitude, double obliquity)
    {
        var lambda = Radians(longitude);
        var beta = Radians(latitude);
        var epsilon = Radians(obliquity);
        var rightAscension = Math.Atan2(
            Math.Sin(lambda) * Math.Cos(epsilon) - Math.Tan(beta) * Math.Sin(epsilon),
            Math.Cos(lambda));
        var declination = Math.Asin(Math.Sin(beta) * Math.Cos(epsilon) + Math.Cos(beta) * Math.Sin(epsilon) * Math.Sin(lambda));
        return new Equatorial(Normalized(Degrees(rightAscension)), Degrees(declination));
    }

    /// <summary>Reduces an angle to [0, 360). <c>%</c> is fmod, like Swift's <c>truncatingRemainder</c>.</summary>
    /// <param name="angle">An angle, degrees.</param>
    /// <returns>The same angle in [0, 360).</returns>
    internal static double Normalized(double angle)
    {
        var reduced = angle % 360;
        return reduced < 0 ? reduced + 360 : reduced;
    }

    /// <summary>Converts degrees to radians.</summary>
    /// <param name="degrees">An angle in degrees.</param>
    /// <returns>The angle in radians.</returns>
    internal static double Radians(double degrees) => degrees * Math.PI / 180;
    /// <summary>Converts radians to degrees.</summary>
    /// <param name="radians">An angle in radians.</param>
    /// <returns>The angle in degrees.</returns>
    internal static double Degrees(double radians) => radians * 180 / Math.PI;
}

/// <summary>Apparent position of the Sun, Meeus ch. 25 low-precision method (~0.01°).</summary>
public static class Solar
{
    /// <summary>The Sun's apparent equatorial position.</summary>
    /// <param name="julianDay">The Julian Day.</param>
    /// <returns>Right ascension and declination, degrees.</returns>
    public static Equatorial Equatorial(double julianDay) => Position(julianDay).Equatorial;

    /// <summary>Geometric altitude of the Sun's centre in degrees, ignoring refraction and parallax.</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="coordinate">The observer.</param>
    /// <returns>The altitude, degrees.</returns>
    public static double Altitude(double time, Coordinate coordinate) =>
        AstroMath.Horizontal(Equatorial(AstroMath.JulianDay(time)), time, coordinate);

    /// <summary>Apparent equatorial position and Earth–Sun distance in AU.</summary>
    /// <param name="julianDay">The Julian Day.</param>
    /// <returns>The position and the distance in AU.</returns>
    internal static (Equatorial Equatorial, double Distance) Position(double julianDay)
    {
        var t = AstroMath.Centuries(julianDay);
        var meanLongitude = 280.46646 + 36000.76983 * t + 0.0003032 * t * t;
        var meanAnomaly = 357.52911 + 35999.05029 * t - 0.0001537 * t * t;
        var eccentricity = 0.016708634 - 0.000042037 * t - 0.0000001267 * t * t;
        var m = AstroMath.Radians(meanAnomaly);
        var center = (1.914602 - 0.004817 * t - 0.000014 * t * t) * Math.Sin(m)
            + (0.019993 - 0.000101 * t) * Math.Sin(2 * m)
            + 0.000289 * Math.Sin(3 * m);
        var trueLongitude = meanLongitude + center;
        var trueAnomaly = AstroMath.Radians(meanAnomaly + center);
        var distance = 1.000001018 * (1 - eccentricity * eccentricity) / (1 + eccentricity * Math.Cos(trueAnomaly));

        var node = AstroMath.Radians(125.04 - 1934.136 * t);
        var apparentLongitude = trueLongitude - 0.00569 - 0.00478 * Math.Sin(node);
        var obliquity = AstroMath.MeanObliquity(t) + 0.00256 * Math.Cos(node);
        return (AstroMath.ToEquatorial(apparentLongitude, 0, obliquity), distance);
    }
}
