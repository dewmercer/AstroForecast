// AstroForecastKit/Sources/AstroForecastKit/Sky/Planets.swift
//
// Purpose:
//   Planet positions and altitudes from JPL's approximate Keplerian elements, for the planets shown in
//   "What's up".
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// The planets the app looks for (the naked-eye ones and the two ice giants).
public enum Planet: String, CaseIterable, Sendable {
    /// The planets, from the Sun outwards.
    case mercury, venus, mars, jupiter, saturn, uranus, neptune
}

/// Planet positions from JPL's Keplerian elements and their rates (Standish, "Approximate Positions of the
/// Planets", table 1, valid 1800–2050): a few arcminutes, plenty for rise times and altitudes to the degree.
public enum Planets {
    /// One planet's orbital elements at J2000 and their rates per Julian century.
    private struct Elements {
        // a (AU), e, I, L, ϖ (longitude of perihelion), Ω (node), in degrees; each with its rate per Julian century.
        /// Semi-major axis (AU) and its rate.
        let a: Double, aRate: Double
        /// Eccentricity and its rate.
        let e: Double, eRate: Double
        /// Inclination (degrees) and its rate.
        let i: Double, iRate: Double
        /// Mean longitude (degrees) and its rate.
        let l: Double, lRate: Double
        /// Longitude of perihelion (degrees) and its rate.
        let perihelion: Double, perihelionRate: Double
        /// Longitude of the ascending node (degrees) and its rate.
        let node: Double, nodeRate: Double
    }

    /// The Earth–Moon barycentre's elements, for the geocentric view.
    private static let earth = Elements(
        a: 1.00000261, aRate: 0.00000562, e: 0.01671123, eRate: -0.00004392, i: -0.00001531, iRate: -0.01294668,
        l: 100.46457166, lRate: 35999.37244981, perihelion: 102.93768193, perihelionRate: 0.32327364,
        node: 0, nodeRate: 0
    )

    /// A planet's elements.
    /// - Parameter planet: The planet.
    /// - Returns: Its elements.
    private static func elements(_ planet: Planet) -> Elements {
        switch planet {
        case .mercury: Elements(
            a: 0.38709927, aRate: 0.00000037, e: 0.20563593, eRate: 0.00001906, i: 7.00497902, iRate: -0.00594749,
            l: 252.25032350, lRate: 149472.67411175, perihelion: 77.45779628, perihelionRate: 0.16047689,
            node: 48.33076593, nodeRate: -0.12534081)
        case .venus: Elements(
            a: 0.72333566, aRate: 0.00000390, e: 0.00677672, eRate: -0.00004107, i: 3.39467605, iRate: -0.00078890,
            l: 181.97909950, lRate: 58517.81538729, perihelion: 131.60246718, perihelionRate: 0.00268329,
            node: 76.67984255, nodeRate: -0.27769418)
        case .mars: Elements(
            a: 1.52371034, aRate: 0.00001847, e: 0.09339410, eRate: 0.00007882, i: 1.84969142, iRate: -0.00813131,
            l: -4.55343205, lRate: 19140.30268499, perihelion: -23.94362959, perihelionRate: 0.44441088,
            node: 49.55953891, nodeRate: -0.29257343)
        case .jupiter: Elements(
            a: 5.20288700, aRate: -0.00011607, e: 0.04838624, eRate: -0.00013253, i: 1.30439695, iRate: -0.00183714,
            l: 34.39644051, lRate: 3034.74612775, perihelion: 14.72847983, perihelionRate: 0.21252668,
            node: 100.47390909, nodeRate: 0.20469106)
        case .saturn: Elements(
            a: 9.53667594, aRate: -0.00125060, e: 0.05386179, eRate: -0.00050991, i: 2.48599187, iRate: 0.00193609,
            l: 49.95424423, lRate: 1222.49362201, perihelion: 92.59887831, perihelionRate: -0.41897216,
            node: 113.66242448, nodeRate: -0.28867794)
        case .uranus: Elements(
            a: 19.18916464, aRate: -0.00196176, e: 0.04725744, eRate: -0.00004397, i: 0.77263783, iRate: -0.00242939,
            l: 313.23810451, lRate: 428.48202785, perihelion: 170.95427630, perihelionRate: 0.40805281,
            node: 74.01692503, nodeRate: 0.04240589)
        case .neptune: Elements(
            a: 30.06992276, aRate: 0.00026291, e: 0.00859048, eRate: 0.00005105, i: 1.77004347, iRate: 0.00035372,
            l: -55.12002969, lRate: 218.45945325, perihelion: 44.96476227, perihelionRate: -0.32241464,
            node: 131.78422574, nodeRate: -0.00508664)
        }
    }

    /// Heliocentric ecliptic position (J2000 ecliptic and equinox), in AU.
    /// - Parameters:
    ///   - el: The orbital elements.
    ///   - t: Julian centuries since J2000.0.
    /// - Returns: The x, y and z coordinates, AU.
    private static func heliocentric(_ el: Elements, t: Double) -> (x: Double, y: Double, z: Double) {
        let a = el.a + el.aRate * t
        let e = el.e + el.eRate * t
        let i = AstroMath.radians(el.i + el.iRate * t)
        let l = el.l + el.lRate * t
        let perihelion = el.perihelion + el.perihelionRate * t
        let nodeDegrees = el.node + el.nodeRate * t
        let node = AstroMath.radians(nodeDegrees)
        let argument = AstroMath.radians(perihelion - nodeDegrees)
        var meanAnomaly = AstroMath.normalized(l - perihelion)
        if meanAnomaly > 180 { meanAnomaly -= 360 }
        let m = AstroMath.radians(meanAnomaly)
        // Kepler's equation by Newton's method.
        var eccentric = m + e * sin(m)
        for _ in 0..<8 {
            eccentric -= (eccentric - e * sin(eccentric) - m) / (1 - e * cos(eccentric))
        }
        let xOrbit = a * (cos(eccentric) - e)
        let yOrbit = a * sqrt(1 - e * e) * sin(eccentric)
        let (cw, sw, cn, sn, ci, si) = (cos(argument), sin(argument), cos(node), sin(node), cos(i), sin(i))
        return (
            (cw * cn - sw * sn * ci) * xOrbit + (-sw * cn - cw * sn * ci) * yOrbit,
            (cw * sn + sw * cn * ci) * xOrbit + (-sw * sn + cw * cn * ci) * yOrbit,
            (sw * si) * xOrbit + (cw * si) * yOrbit
        )
    }

    /// Geocentric right ascension and declination, referred to the equinox of date (precession in longitude
    /// applied; light time, aberration and nutation left out: well under the elements' own error).
    /// - Parameters:
    ///   - planet: The planet.
    ///   - julianDay: The Julian Day.
    /// - Returns: Its geocentric right ascension and declination, degrees.
    public static func equatorial(_ planet: Planet, julianDay: Double) -> Equatorial {
        let t = AstroMath.centuries(julianDay: julianDay)
        let p = heliocentric(elements(planet), t: t)
        let e = heliocentric(earth, t: t)
        let (x, y, z) = (p.x - e.x, p.y - e.y, p.z - e.z)
        let longitude = AstroMath.degrees(atan2(y, x)) + 1.396971 * t
        let latitude = AstroMath.degrees(atan2(z, sqrt(x * x + y * y)))
        return AstroMath.equatorial(longitude: longitude, latitude: latitude, obliquity: AstroMath.meanObliquity(t: t))
    }

    /// Altitude in degrees, without refraction.
    /// - Parameters:
    ///   - planet: The planet.
    ///   - date: The instant.
    ///   - coordinate: The observer.
    /// - Returns: The altitude, degrees.
    public static func altitude(_ planet: Planet, at date: Date, coordinate: Coordinate) -> Double {
        AstroMath.horizontal(equatorial(planet, julianDay: AstroMath.julianDay(date)), at: date, coordinate: coordinate)
    }
}
