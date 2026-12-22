// windows/AstroForecast.Core/Astronomy/Lunar.cs
//
// Purpose:
//   The Moon's position, phase and illumination (Meeus).
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

using AstroForecast.Core.Models;

namespace AstroForecast.Core.Astronomy;

// Port of Astronomy/Lunar.swift: apparent position (Meeus ch. 47) and illuminated fraction (ch. 48).
/// <summary>Apparent position (Meeus ch. 47) and illuminated fraction (Meeus ch. 48) of the Moon.</summary>
public static partial class Lunar
{
    /// <summary>The Moon's mean horizontal parallax in degrees.</summary>
    internal const double Parallax = 0.95;
    /// <summary>Kilometres in one astronomical unit.</summary>
    private const double KilometresPerAU = 149_597_870.7;

    /// <summary>The Moon's apparent geocentric equatorial position.</summary>
    /// <param name="julianDay">The Julian Day.</param>
    /// <returns>Right ascension and declination, degrees.</returns>
    public static Equatorial Equatorial(double julianDay) => Position(julianDay).Equatorial;

    /// <summary>
    /// Altitude of the Moon's centre in degrees, with an approximate topocentric parallax correction and no refraction.
    /// </summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <param name="coordinate">The observer.</param>
    /// <returns>The altitude, degrees.</returns>
    public static double Altitude(double time, Coordinate coordinate)
    {
        var geocentric = AstroMath.Horizontal(Equatorial(AstroMath.JulianDay(time)), time, coordinate);
        return geocentric - Parallax * Math.Cos(AstroMath.Radians(geocentric));
    }

    /// <summary>Illuminated fraction of the Moon's disk, 0...1 (Meeus 48.2, 48.3 and 48.1).</summary>
    /// <param name="time">The moment, Unix seconds.</param>
    /// <returns>The illuminated fraction, 0...1.</returns>
    public static double Illumination(double time)
    {
        var julianDay = AstroMath.JulianDay(time);
        var moon = Position(julianDay);
        var sun = Solar.Position(julianDay);
        var sunDistance = sun.Distance * KilometresPerAU;

        var moonDec = AstroMath.Radians(moon.Equatorial.Declination);
        var sunDec = AstroMath.Radians(sun.Equatorial.Declination);
        var raDifference = AstroMath.Radians(sun.Equatorial.RightAscension - moon.Equatorial.RightAscension);
        var cosElongation = Math.Sin(sunDec) * Math.Sin(moonDec) + Math.Cos(sunDec) * Math.Cos(moonDec) * Math.Cos(raDifference);
        var elongation = Math.Acos(Math.Min(1, Math.Max(-1, cosElongation)));
        var phaseAngle = Math.Atan2(sunDistance * Math.Sin(elongation), moon.Distance - sunDistance * Math.Cos(elongation));
        return (1 + Math.Cos(phaseAngle)) / 2;
    }

    /// <summary>Apparent equatorial position and Earth–Moon distance in km (Meeus ch. 47).</summary>
    /// <param name="julianDay">The Julian Day.</param>
    /// <returns>The position and the distance in kilometres.</returns>
    internal static (Equatorial Equatorial, double Distance) Position(double julianDay)
    {
        var t = AstroMath.Centuries(julianDay);
        double t2 = t * t, t3 = t2 * t, t4 = t3 * t;

        var meanLongitude = 218.3164477 + 481267.88123421 * t - 0.0015786 * t2 + t3 / 538_841 - t4 / 65_194_000;
        var elongation = 297.8501921 + 445267.1114034 * t - 0.0018819 * t2 + t3 / 545_868 - t4 / 113_065_000;
        var sunAnomaly = 357.5291092 + 35999.0502909 * t - 0.0001536 * t2 + t3 / 24_490_000;
        var moonAnomaly = 134.9633964 + 477198.8675055 * t + 0.0087414 * t2 + t3 / 69_699 - t4 / 14_712_000;
        var latitudeArgument = 93.2720950 + 483202.0175233 * t - 0.0036539 * t2 - t3 / 3_526_000 + t4 / 863_310_000;
        var a1 = 119.75 + 131.849 * t;
        var a2 = 53.09 + 479264.290 * t;
        var a3 = 313.45 + 481266.484 * t;
        var e = 1 - 0.002516 * t - 0.0000074 * t2;

        /// <summary>A term's angle: its multiples of D, M, M′ and F, summed.</summary>
        /// <param name="term">The series term.</param>
        /// <returns>The angle, radians.</returns>
        double Argument(PeriodicTerm term) => AstroMath.Radians(
            term.D * elongation + term.M * sunAnomaly + term.Mp * moonAnomaly + term.F * latitudeArgument);
        /// <summary>The Earth-orbit eccentricity factor E (or E²) for terms with M (or 2M).</summary>
        /// <param name="term">The series term.</param>
        /// <returns>The factor; 1 for a term without M.</returns>
        double EccentricityFactor(PeriodicTerm term) => Math.Abs(term.M) switch
        {
            1 => e,
            2 => e * e,
            _ => 1,
        };

        double sumL = 0, sumR = 0, sumB = 0;
        foreach (var term in LongitudeDistanceTerms)
        {
            var factor = EccentricityFactor(term);
            var angle = Argument(term);
            sumL += term.Coefficient * factor * Math.Sin(angle);
            sumR += term.DistanceCoefficient * factor * Math.Cos(angle);
        }
        foreach (var term in LatitudeTerms)
            sumB += term.Coefficient * EccentricityFactor(term) * Math.Sin(Argument(term));

        /// <summary>The sine of an angle in degrees.</summary>
        /// <param name="degrees">The angle, degrees.</param>
        /// <returns>The sine, -1 to 1.</returns>
        static double SinDeg(double degrees) => Math.Sin(AstroMath.Radians(degrees));
        sumL += 3958 * SinDeg(a1) + 1962 * SinDeg(meanLongitude - latitudeArgument) + 318 * SinDeg(a2);
        sumB += -2235 * SinDeg(meanLongitude) + 382 * SinDeg(a3)
            + 175 * SinDeg(a1 - latitudeArgument) + 175 * SinDeg(a1 + latitudeArgument)
            + 127 * SinDeg(meanLongitude - moonAnomaly) - 115 * SinDeg(meanLongitude + moonAnomaly);

        var nutation = AstroMath.Nutation(t);
        var longitude = meanLongitude + sumL / 1_000_000 + nutation.Longitude;
        var latitude = sumB / 1_000_000;
        var obliquity = AstroMath.MeanObliquity(t) + nutation.Obliquity;
        var distance = 385000.56 + sumR / 1000;
        return (AstroMath.ToEquatorial(longitude, latitude, obliquity), distance);
    }

    /// <summary>One row of Meeus Table 47.A or 47.B: multiples of D, M, M′, F and the coefficients.</summary>
    /// <param name="D">
    /// The multiple of D (the Moon's mean elongation).
    /// </param>
    /// <param name="M">The multiple of M (the Sun's mean anomaly).</param>
    /// <param name="Mp">The multiple of M′ (the Moon's mean anomaly).</param>
    /// <param name="F">The multiple of F (the Moon's argument of latitude).</param>
    /// <param name="Coefficient">The longitude (or latitude) coefficient, 1e-6 degree.</param>
    /// <param name="DistanceCoefficient">The distance coefficient, 1e-3 km (0 in table 47.B).</param>
    private readonly record struct PeriodicTerm(double D, double M, double Mp, double F, double Coefficient, double DistanceCoefficient = 0);

    /// <summary>Meeus Table 47.A: Σl (1e-6 degree) and Σr (1e-3 km).</summary>
    private static readonly PeriodicTerm[] LongitudeDistanceTerms =
    [
        new(0, 0, 1, 0, 6288774, -20905355),
        new(2, 0, -1, 0, 1274027, -3699111),
        new(2, 0, 0, 0, 658314, -2955968),
        new(0, 0, 2, 0, 213618, -569925),
        new(0, 1, 0, 0, -185116, 48888),
        new(0, 0, 0, 2, -114332, -3149),
        new(2, 0, -2, 0, 58793, 246158),
        new(2, -1, -1, 0, 57066, -152138),
        new(2, 0, 1, 0, 53322, -170733),
        new(2, -1, 0, 0, 45758, -204586),
        new(0, 1, -1, 0, -40923, -129620),
        new(1, 0, 0, 0, -34720, 108743),
        new(0, 1, 1, 0, -30383, 104755),
        new(2, 0, 0, -2, 15327, 10321),
        new(0, 0, 1, 2, -12528, 0),
        new(0, 0, 1, -2, 10980, 79661),
        new(4, 0, -1, 0, 10675, -34782),
        new(0, 0, 3, 0, 10034, -23210),
        new(4, 0, -2, 0, 8548, -21636),
        new(2, 1, -1, 0, -7888, 24208),
        new(2, 1, 0, 0, -6766, 30824),
        new(1, 0, -1, 0, -5163, -8379),
        new(1, 1, 0, 0, 4987, -16675),
        new(2, -1, 1, 0, 4036, -12831),
        new(2, 0, 2, 0, 3994, -10445),
        new(4, 0, 0, 0, 3861, -11650),
        new(2, 0, -3, 0, 3665, 14403),
        new(0, 1, -2, 0, -2689, -7003),
        new(2, 0, -1, 2, -2602, 0),
        new(2, -1, -2, 0, 2390, 10056),
        new(1, 0, 1, 0, -2348, 6322),
        new(2, -2, 0, 0, 2236, -9884),
        new(0, 1, 2, 0, -2120, 5751),
        new(0, 2, 0, 0, -2069, 0),
        new(2, -2, -1, 0, 2048, -4950),
        new(2, 0, 1, -2, -1773, 4130),
        new(2, 0, 0, 2, -1595, 0),
        new(4, -1, -1, 0, 1215, -3958),
        new(0, 0, 2, 2, -1110, 0),
        new(3, 0, -1, 0, -892, 3258),
        new(2, 1, 1, 0, -810, 2616),
        new(4, -1, -2, 0, 759, -1897),
        new(0, 2, -1, 0, -713, -2117),
        new(2, 2, -1, 0, -700, 2354),
        new(2, 1, -2, 0, 691, 0),
        new(2, -1, 0, -2, 596, 0),
        new(4, 0, 1, 0, 549, -1423),
        new(0, 0, 4, 0, 537, -1117),
        new(4, -1, 0, 0, 520, -1571),
        new(1, 0, -2, 0, -487, -1739),
        new(2, 1, 0, -2, -399, 0),
        new(0, 0, 2, -2, -381, -4421),
        new(1, 1, 1, 0, 351, 0),
        new(3, 0, -2, 0, -340, 0),
        new(4, 0, -3, 0, 330, 0),
        new(2, -1, 2, 0, 327, 0),
        new(0, 2, 1, 0, -323, 1165),
        new(1, 1, -1, 0, 299, 0),
        new(2, 0, 3, 0, 294, 0),
        new(2, 0, -1, -2, 0, 8752),
    ];

    /// <summary>Meeus Table 47.B: Σb (1e-6 degree).</summary>
    private static readonly PeriodicTerm[] LatitudeTerms =
    [
        new(0, 0, 0, 1, 5128122),
        new(0, 0, 1, 1, 280602),
        new(0, 0, 1, -1, 277693),
        new(2, 0, 0, -1, 173237),
        new(2, 0, -1, 1, 55413),
        new(2, 0, -1, -1, 46271),
        new(2, 0, 0, 1, 32573),
        new(0, 0, 2, 1, 17198),
        new(2, 0, 1, -1, 9266),
        new(0, 0, 2, -1, 8822),
        new(2, -1, 0, -1, 8216),
        new(2, 0, -2, -1, 4324),
        new(2, 0, 1, 1, 4200),
        new(2, 1, 0, -1, -3359),
        new(2, -1, -1, 1, 2463),
        new(2, -1, 0, 1, 2211),
        new(2, -1, -1, -1, 2065),
        new(0, 1, -1, -1, -1870),
        new(4, 0, -1, -1, 1828),
        new(0, 1, 0, 1, -1794),
        new(0, 0, 0, 3, -1749),
        new(0, 1, -1, 1, -1565),
        new(1, 0, 0, 1, -1491),
        new(0, 1, 1, 1, -1475),
        new(0, 1, 1, -1, -1410),
        new(0, 1, 0, -1, -1344),
        new(1, 0, 0, -1, -1335),
        new(0, 0, 3, 1, 1107),
        new(4, 0, 0, -1, 1021),
        new(4, 0, -1, 1, 833),
        new(0, 0, 1, -3, 777),
        new(4, 0, -2, 1, 671),
        new(2, 0, 0, -3, 607),
        new(2, 0, 2, -1, 596),
        new(2, -1, 1, -1, 491),
        new(2, 0, -2, 1, -451),
        new(0, 0, 3, -1, 439),
        new(2, 0, 2, 1, 422),
        new(2, 0, -3, -1, 421),
        new(2, 1, -1, 1, -366),
        new(2, 1, 0, 1, -351),
        new(4, 0, 0, 1, 331),
        new(2, -1, 1, 1, 315),
        new(2, -2, 0, -1, 302),
        new(0, 0, 1, 3, -283),
        new(2, 1, 1, -1, -229),
        new(1, 1, 0, -1, 223),
        new(1, 1, 0, 1, 223),
        new(0, 1, -2, -1, -220),
        new(2, 1, -1, -1, -220),
        new(1, 0, 1, 1, -185),
        new(2, -1, -2, -1, 181),
        new(0, 1, 2, 1, -177),
        new(4, 0, -2, -1, 176),
        new(4, -1, -1, -1, 166),
        new(1, 0, 1, -1, -164),
        new(4, 0, 1, -1, 132),
        new(1, 0, -1, -1, -119),
        new(4, -1, 0, -1, 115),
        new(2, -2, 0, 1, 107),
    ];
}
