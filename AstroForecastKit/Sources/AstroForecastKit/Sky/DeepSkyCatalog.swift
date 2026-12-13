// AstroForecastKit/Sources/AstroForecastKit/Sky/DeepSkyCatalog.swift
//
// Purpose:
//   The deep-sky catalogue: a curated list of the brighter Messier objects with their J2000 positions,
//   types and magnitudes, for the "What's up" list.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// The kinds of deep-sky object in the catalogue.
public enum DeepSkyType: String, Sendable, Equatable, CaseIterable {
    /// Galaxy; globular cluster; open cluster; nebula; planetary nebula; supernova remnant.
    case galaxy, globularCluster, openCluster, nebula, planetaryNebula, supernovaRemnant
}

/// A deep-sky object, at its J2000 position (precession since 2000 moves it well under a degree, which doesn't
/// matter for "is it well up tonight").
public struct DeepSkyObject: Sendable, Equatable {
    /// The catalogue designation, e.g. "M31".
    public let id: String
    /// What kind of object it is.
    public let type: DeepSkyType
    /// Its J2000 right ascension and declination.
    public let position: Equatorial
    /// Visual magnitude: lower is brighter.
    public let magnitude: Double

    /// Creates an object from catalogue notation.
    /// - Parameters:
    ///   - id: The designation, e.g. "M31".
    ///   - type: The kind of object.
    ///   - hours: Right ascension, hours.
    ///   - minutes: Right ascension, minutes.
    ///   - degrees: Declination, whole degrees (negative in the south).
    ///   - arcminutes: Declination, arcminutes (carrying the sign when `degrees` is 0).
    ///   - magnitude: Visual magnitude.
    init(_ id: String, _ type: DeepSkyType, ra hours: Double, _ minutes: Double, dec degrees: Double, _ arcminutes: Double,
         mag magnitude: Double) {
        self.id = id
        self.type = type
        let declination = degrees < 0 || (degrees == 0 && arcminutes < 0)
            ? degrees - abs(arcminutes) / 60 : degrees + arcminutes / 60
        position = Equatorial(rightAscension: (hours + minutes / 60) * 15, declination: declination)
        self.magnitude = magnitude
    }

    /// Objects are equal when their designations are.
    /// - Parameters:
    ///   - lhs: One object.
    ///   - rhs: The other.
    /// - Returns: True for the same designation.
    public static func == (lhs: DeepSkyObject, rhs: DeepSkyObject) -> Bool { lhs.id == rhs.id }
}

/// A curated set of the brighter Messier objects: the showpieces of a small telescope or binoculars. Fainter
/// Messier galaxies and the far-southern sky's showpieces (not in Messier's list) are left out.
public enum DeepSkyCatalog {
    /// The catalogue, in Messier order.
    public static let objects: [DeepSkyObject] = [
        .init("M1", .supernovaRemnant, ra: 5, 34.5, dec: 22, 1, mag: 8.4),
        .init("M2", .globularCluster, ra: 21, 33.5, dec: -0, -49, mag: 6.5),
        .init("M3", .globularCluster, ra: 13, 42.2, dec: 28, 23, mag: 6.2),
        .init("M4", .globularCluster, ra: 16, 23.6, dec: -26, 32, mag: 5.6),
        .init("M5", .globularCluster, ra: 15, 18.6, dec: 2, 5, mag: 5.6),
        .init("M6", .openCluster, ra: 17, 40.3, dec: -32, 15, mag: 4.2),
        .init("M7", .openCluster, ra: 17, 53.9, dec: -34, 48, mag: 3.3),
        .init("M8", .nebula, ra: 18, 3.6, dec: -24, 23, mag: 6.0),
        .init("M10", .globularCluster, ra: 16, 57.1, dec: -4, 6, mag: 6.6),
        .init("M11", .openCluster, ra: 18, 51.1, dec: -6, 16, mag: 5.8),
        .init("M12", .globularCluster, ra: 16, 47.2, dec: -1, 57, mag: 6.7),
        .init("M13", .globularCluster, ra: 16, 41.7, dec: 36, 28, mag: 5.8),
        .init("M15", .globularCluster, ra: 21, 30.0, dec: 12, 10, mag: 6.2),
        .init("M16", .nebula, ra: 18, 18.8, dec: -13, 47, mag: 6.0),
        .init("M17", .nebula, ra: 18, 20.8, dec: -16, 11, mag: 6.0),
        .init("M20", .nebula, ra: 18, 2.6, dec: -23, 2, mag: 6.3),
        .init("M22", .globularCluster, ra: 18, 36.4, dec: -23, 54, mag: 5.1),
        .init("M27", .planetaryNebula, ra: 19, 59.6, dec: 22, 43, mag: 7.5),
        .init("M31", .galaxy, ra: 0, 42.7, dec: 41, 16, mag: 3.4),
        .init("M33", .galaxy, ra: 1, 33.9, dec: 30, 39, mag: 5.7),
        .init("M35", .openCluster, ra: 6, 8.9, dec: 24, 20, mag: 5.1),
        .init("M36", .openCluster, ra: 5, 36.1, dec: 34, 8, mag: 6.0),
        .init("M37", .openCluster, ra: 5, 52.4, dec: 32, 33, mag: 5.6),
        .init("M38", .openCluster, ra: 5, 28.7, dec: 35, 50, mag: 6.4),
        .init("M39", .openCluster, ra: 21, 32.2, dec: 48, 26, mag: 4.6),
        .init("M41", .openCluster, ra: 6, 46.0, dec: -20, 44, mag: 4.5),
        .init("M42", .nebula, ra: 5, 35.4, dec: -5, 27, mag: 4.0),
        .init("M44", .openCluster, ra: 8, 40.1, dec: 19, 59, mag: 3.7),
        .init("M45", .openCluster, ra: 3, 47.0, dec: 24, 7, mag: 1.6),
        .init("M46", .openCluster, ra: 7, 41.8, dec: -14, 49, mag: 6.1),
        .init("M47", .openCluster, ra: 7, 36.6, dec: -14, 30, mag: 4.4),
        .init("M48", .openCluster, ra: 8, 13.8, dec: -5, 48, mag: 5.5),
        .init("M50", .openCluster, ra: 7, 3.2, dec: -8, 20, mag: 5.9),
        .init("M51", .galaxy, ra: 13, 29.9, dec: 47, 12, mag: 8.4),
        .init("M52", .openCluster, ra: 23, 24.2, dec: 61, 35, mag: 7.3),
        .init("M55", .globularCluster, ra: 19, 40.0, dec: -30, 58, mag: 6.3),
        .init("M57", .planetaryNebula, ra: 18, 53.6, dec: 33, 2, mag: 8.8),
        .init("M63", .galaxy, ra: 13, 15.8, dec: 42, 2, mag: 8.6),
        .init("M64", .galaxy, ra: 12, 56.7, dec: 21, 41, mag: 8.5),
        .init("M67", .openCluster, ra: 8, 51.4, dec: 11, 49, mag: 6.1),
        .init("M81", .galaxy, ra: 9, 55.6, dec: 69, 4, mag: 6.9),
        .init("M82", .galaxy, ra: 9, 55.8, dec: 69, 41, mag: 8.4),
        .init("M83", .galaxy, ra: 13, 37.0, dec: -29, 52, mag: 7.6),
        .init("M87", .galaxy, ra: 12, 30.8, dec: 12, 23, mag: 8.6),
        .init("M92", .globularCluster, ra: 17, 17.1, dec: 43, 8, mag: 6.4),
        .init("M94", .galaxy, ra: 12, 50.9, dec: 41, 7, mag: 8.2),
        .init("M97", .planetaryNebula, ra: 11, 14.8, dec: 55, 1, mag: 9.9),
        .init("M101", .galaxy, ra: 14, 3.2, dec: 54, 21, mag: 7.9),
        .init("M104", .galaxy, ra: 12, 40.0, dec: -11, 37, mag: 8.0),
        .init("M106", .galaxy, ra: 12, 19.0, dec: 47, 18, mag: 8.4),
    ]
}
