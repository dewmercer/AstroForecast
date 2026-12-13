// AstroForecastKit/Sources/AstroForecastKit/Astronomy/Solar.swift
//
// Purpose:
//   The Sun's apparent position, distance and altitude (Meeus's low-precision method), used for
//   twilight and night boundaries.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Apparent position of the Sun, Meeus ch. 25 low-precision method (~0.01°).
public enum Solar {
    /// The Sun's apparent equatorial position.
    /// - Parameter julianDay: The Julian Day.
    /// - Returns: Right ascension and declination, degrees.
    public static func equatorial(julianDay: Double) -> Equatorial {
        position(julianDay: julianDay).equatorial
    }

    /// Geometric altitude of the Sun's centre in degrees, ignoring refraction and parallax.
    /// - Parameters:
    ///   - date: The instant.
    ///   - coordinate: The observer.
    /// - Returns: The altitude, degrees.
    public static func altitude(at date: Date, coordinate: Coordinate) -> Double {
        let position = equatorial(julianDay: AstroMath.julianDay(date))
        return AstroMath.horizontal(position, at: date, coordinate: coordinate)
    }

    /// Apparent equatorial position and Earth–Sun distance in astronomical units.
    /// - Parameter julianDay: The Julian Day.
    /// - Returns: The position and the distance in AU.
    static func position(julianDay: Double) -> (equatorial: Equatorial, distance: Double) {
        let t = AstroMath.centuries(julianDay: julianDay)
        let meanLongitude = 280.46646 + 36000.76983 * t + 0.0003032 * t * t
        let meanAnomaly = 357.52911 + 35999.05029 * t - 0.0001537 * t * t
        let eccentricity = 0.016708634 - 0.000042037 * t - 0.0000001267 * t * t
        let m = AstroMath.radians(meanAnomaly)
        let center = (1.914602 - 0.004817 * t - 0.000014 * t * t) * sin(m)
            + (0.019993 - 0.000101 * t) * sin(2 * m)
            + 0.000289 * sin(3 * m)
        let trueLongitude = meanLongitude + center
        let trueAnomaly = AstroMath.radians(meanAnomaly + center)
        let distance = 1.000001018 * (1 - eccentricity * eccentricity)
            / (1 + eccentricity * cos(trueAnomaly))

        let node = AstroMath.radians(125.04 - 1934.136 * t)
        let apparentLongitude = trueLongitude - 0.00569 - 0.00478 * sin(node)
        let obliquity = AstroMath.meanObliquity(t: t) + 0.00256 * cos(node)
        let equatorial = AstroMath.equatorial(
            longitude: apparentLongitude, latitude: 0, obliquity: obliquity
        )
        return (equatorial, distance)
    }
}
