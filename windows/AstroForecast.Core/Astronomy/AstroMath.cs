using AstroForecast.Core.Models;

namespace AstroForecast.Core.Astronomy;

// Ports of Astronomy/{AstroMath,Solar}.swift (Meeus, Astronomical Algorithms, 2nd ed.; ΔT ignored).

/// Geocentric equatorial coordinates, in degrees.
public readonly record struct Equatorial(double RightAscension, double Declination);

public static class AstroMath
{
    private const double UnixEpochJulianDay = 2440587.5;
    internal const double J2000 = 2451545.0;

    /// Julian Day of an instant (Meeus ch. 7).
    public static double JulianDay(double time) => time / 86400 + UnixEpochJulianDay;

    /// Altitude in degrees of `position` seen from `coordinate` at `time`, without refraction or parallax (Meeus 13.6).
    public static double Horizontal(Equatorial position, double time, Coordinate coordinate)
    {
        var hourAngle = GreenwichMeanSiderealTime(JulianDay(time)) + coordinate.Longitude - position.RightAscension;
        var latitude = Radians(coordinate.Latitude);
        var declination = Radians(position.Declination);
        var sinAltitude = Math.Sin(latitude) * Math.Sin(declination)
            + Math.Cos(latitude) * Math.Cos(declination) * Math.Cos(Radians(hourAngle));
        return Degrees(Math.Asin(Math.Min(1, Math.Max(-1, sinAltitude))));
    }

    internal static double Centuries(double julianDay) => (julianDay - J2000) / 36525;

    /// Mean sidereal time at Greenwich, degrees (Meeus 12.4).
    internal static double GreenwichMeanSiderealTime(double julianDay)
    {
        var t = Centuries(julianDay);
        return Normalized(280.46061837 + 360.98564736629 * (julianDay - J2000)
            + 0.000387933 * t * t - t * t * t / 38_710_000);
    }

    /// Nutation in longitude and obliquity, degrees (Meeus ch. 22, 0.5″).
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

    /// Mean obliquity of the ecliptic, degrees (Meeus 22.2).
    internal static double MeanObliquity(double t) =>
        23 + 26 / 60.0 + (21.448 - 46.8150 * t - 0.00059 * t * t + 0.001813 * t * t * t) / 3600;

    /// Apparent ecliptic to equatorial coordinates (Meeus 13.3 and 13.4).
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

    /// Reduces an angle to [0, 360). `%` is fmod, like Swift's `truncatingRemainder`.
    internal static double Normalized(double angle)
    {
        var reduced = angle % 360;
        return reduced < 0 ? reduced + 360 : reduced;
    }

    internal static double Radians(double degrees) => degrees * Math.PI / 180;
    internal static double Degrees(double radians) => radians * 180 / Math.PI;
}

/// Apparent position of the Sun, Meeus ch. 25 low-precision method (~0.01°).
public static class Solar
{
    public static Equatorial Equatorial(double julianDay) => Position(julianDay).Equatorial;

    /// Geometric altitude of the Sun's centre in degrees, ignoring refraction and parallax.
    public static double Altitude(double time, Coordinate coordinate) =>
        AstroMath.Horizontal(Equatorial(AstroMath.JulianDay(time)), time, coordinate);

    /// Apparent equatorial position and Earth–Sun distance in AU.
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
