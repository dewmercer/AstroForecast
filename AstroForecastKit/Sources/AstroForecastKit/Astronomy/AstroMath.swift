import Foundation

/// Geocentric equatorial coordinates, in degrees.
public struct Equatorial: Sendable {
    public var rightAscension: Double
    public var declination: Double

    public init(rightAscension: Double, declination: Double) {
        self.rightAscension = rightAscension
        self.declination = declination
    }
}

/// Shared helpers from Meeus, *Astronomical Algorithms* (2nd ed.).
/// ΔT is ignored throughout: UT is used where Meeus asks for TD.
public enum AstroMath {
    private static let unixEpochJulianDay = 2440587.5
    static let j2000 = 2451545.0

    /// Julian Day of an instant (Meeus ch. 7).
    public static func julianDay(_ date: Date) -> Double {
        date.timeIntervalSince1970 / 86400 + unixEpochJulianDay
    }

    /// Altitude in degrees above the horizon of `position` seen from `coordinate` at `date`,
    /// without refraction or parallax (Meeus 13.6).
    public static func horizontal(_ position: Equatorial, at date: Date, coordinate: Coordinate) -> Double {
        let hourAngle = greenwichMeanSiderealTime(julianDay: julianDay(date))
            + coordinate.longitude - position.rightAscension
        let latitude = radians(coordinate.latitude)
        let declination = radians(position.declination)
        let sinAltitude = sin(latitude) * sin(declination)
            + cos(latitude) * cos(declination) * cos(radians(hourAngle))
        return degrees(asin(min(1, max(-1, sinAltitude))))
    }

    /// Julian centuries since J2000.0.
    static func centuries(julianDay: Double) -> Double {
        (julianDay - j2000) / 36525
    }

    /// Mean sidereal time at Greenwich, in degrees (Meeus 12.4).
    static func greenwichMeanSiderealTime(julianDay: Double) -> Double {
        let t = centuries(julianDay: julianDay)
        return normalized(
            280.46061837 + 360.98564736629 * (julianDay - j2000)
                + 0.000387933 * t * t - t * t * t / 38_710_000
        )
    }

    /// Nutation in longitude and obliquity, in degrees (Meeus ch. 22, 0.5″ accuracy).
    static func nutation(t: Double) -> (longitude: Double, obliquity: Double) {
        let node = radians(125.04452 - 1934.136261 * t)
        let sunLongitude = radians(280.4665 + 36000.7698 * t)
        let moonLongitude = radians(218.3165 + 481267.8813 * t)
        let longitude = -17.20 * sin(node) - 1.32 * sin(2 * sunLongitude)
            - 0.23 * sin(2 * moonLongitude) + 0.21 * sin(2 * node)
        let obliquity = 9.20 * cos(node) + 0.57 * cos(2 * sunLongitude)
            + 0.10 * cos(2 * moonLongitude) - 0.09 * cos(2 * node)
        return (longitude / 3600, obliquity / 3600)
    }

    /// Mean obliquity of the ecliptic, in degrees (Meeus 22.2).
    static func meanObliquity(t: Double) -> Double {
        23 + 26 / 60.0 + (21.448 - 46.8150 * t - 0.00059 * t * t + 0.001813 * t * t * t) / 3600
    }

    /// Converts apparent ecliptic coordinates to equatorial ones (Meeus 13.3 and 13.4).
    static func equatorial(longitude: Double, latitude: Double, obliquity: Double) -> Equatorial {
        let lambda = radians(longitude)
        let beta = radians(latitude)
        let epsilon = radians(obliquity)
        let rightAscension = atan2(
            sin(lambda) * cos(epsilon) - tan(beta) * sin(epsilon),
            cos(lambda)
        )
        let declination = asin(sin(beta) * cos(epsilon) + cos(beta) * sin(epsilon) * sin(lambda))
        return Equatorial(
            rightAscension: normalized(degrees(rightAscension)),
            declination: degrees(declination)
        )
    }

    /// Reduces an angle to [0, 360).
    static func normalized(_ angle: Double) -> Double {
        let reduced = angle.truncatingRemainder(dividingBy: 360)
        return reduced < 0 ? reduced + 360 : reduced
    }

    static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
    static func degrees(_ radians: Double) -> Double { radians * 180 / .pi }
}
