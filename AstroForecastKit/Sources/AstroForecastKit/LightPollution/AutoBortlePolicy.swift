// AstroForecastKit/Sources/AstroForecastKit/LightPollution/AutoBortlePolicy.swift
//
// Purpose:
//   The rules for automatic Bortle classes: when a place needs a lookup and how a result is applied without
//   ever replacing a class the user set.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// When to look a place's Bortle class up, and how to record the answer.
public enum AutoBortlePolicy {
    /// How far (km) the current location must be from where its class was looked up before it looks up again.
    /// Fixed at 10: Bortle can fall from 8 to 4 within 20 to 30 km of a city.
    public static let moveThresholdKilometres = 10.0

    /// Whether a place should be looked up now.
    /// - Parameters:
    ///   - place: The place.
    ///   - settingOn: Whether "Set Bortle class automatically" is on.
    /// - Returns: False when the setting is off or the user set the class; true when the place has no class; for an
    ///   automatic class, true only for the current location when it has no pull point or is at least
    ///   `moveThresholdKilometres` from it.
    public static func needsLookup(for place: Place, settingOn: Bool) -> Bool {
        guard settingOn else { return false }
        if place.bortle != nil && !place.bortleIsAutomatic { return false }
        if place.bortle == nil { return true }
        guard place.isCurrentLocation else { return false }
        guard let pulledAt = place.bortlePulledAt else { return true }
        return place.coordinate.distanceKilometres(to: pulledAt) >= moveThresholdKilometres
    }

    /// Records a lookup's answer on a place.
    /// - Parameters:
    ///   - bortle: The class found (1...9), or nil to clear an automatic class.
    ///   - pulledAt: Where it was looked up.
    ///   - place: The place.
    /// - Returns: The place with the automatic class (or none); unchanged when the user set the class.
    public static func applying(_ bortle: Int?, pulledAt: Coordinate, to place: Place) -> Place {
        if place.bortle != nil && !place.bortleIsAutomatic { return place }
        var result = place
        result.bortle = bortle
        result.bortleIsAutomatic = bortle != nil
        result.bortlePulledAt = bortle == nil ? nil : pulledAt
        return result
    }
}
