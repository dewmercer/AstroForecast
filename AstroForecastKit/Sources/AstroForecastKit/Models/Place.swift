// AstroForecastKit/Sources/AstroForecastKit/Models/Place.swift
//
// Purpose:
//   A place the user forecasts for (a saved place or the current location), with its name, coordinate
//   and optional Bortle class.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// A named place to forecast for. Saved places and the current location share this type.
public struct Place: Codable, Identifiable, Hashable, Sendable {
    /// The place's stable identity, kept across renames and syncs.
    public var id: UUID
    /// The name shown in the place list, e.g. "London".
    public var name: String
    /// Where the place is.
    public var coordinate: Coordinate
    /// True for the device's current location rather than a saved place.
    public var isCurrentLocation: Bool
    /// The sky's Bortle class, 1 (darkest) to 9 (inner city), when the user has set it. It caps deep sky.
    public var bortle: Int?

    /// Creates a place.
    /// - Parameters:
    ///   - id: Its identity; a new one by default.
    ///   - name: The name shown for it.
    ///   - coordinate: Where it is.
    ///   - isCurrentLocation: True for the device's current location.
    ///   - bortle: Its Bortle class (1...9), or nil when unknown.
    public init(id: UUID = UUID(), name: String, coordinate: Coordinate, isCurrentLocation: Bool = false,
                bortle: Int? = nil) {
        self.id = id
        self.name = name
        self.coordinate = coordinate
        self.isCurrentLocation = isCurrentLocation
        self.bortle = bortle
    }

    /// The Bortle classes a place can have.
    public static let bortleClasses = 1...9
}
