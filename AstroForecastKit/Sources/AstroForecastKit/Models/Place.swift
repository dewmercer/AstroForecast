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
    /// True when `bortle` was found automatically (lightpollutionmap.info) rather than set by the user. A class
    /// the user set is never replaced automatically.
    public var bortleIsAutomatic: Bool
    /// Where an automatic class was looked up, so the current location can look up again once it has moved far
    /// enough; nil when there is no automatic class.
    public var bortlePulledAt: Coordinate?

    /// Creates a place.
    /// - Parameters:
    ///   - id: Its identity; a new one by default.
    ///   - name: The name shown for it.
    ///   - coordinate: Where it is.
    ///   - isCurrentLocation: True for the device's current location.
    ///   - bortle: Its Bortle class (1...9), or nil when unknown.
    ///   - bortleIsAutomatic: True when the class was found automatically; false (the default) for the user's own.
    ///   - bortlePulledAt: Where an automatic class was looked up, or nil.
    public init(id: UUID = UUID(), name: String, coordinate: Coordinate, isCurrentLocation: Bool = false,
                bortle: Int? = nil, bortleIsAutomatic: Bool = false, bortlePulledAt: Coordinate? = nil) {
        self.id = id
        self.name = name
        self.coordinate = coordinate
        self.isCurrentLocation = isCurrentLocation
        self.bortle = bortle
        self.bortleIsAutomatic = bortleIsAutomatic
        self.bortlePulledAt = bortlePulledAt
    }

    /// The JSON keys, one per stored property.
    private enum CodingKeys: String, CodingKey {
        case id, name, coordinate, isCurrentLocation, bortle, bortleIsAutomatic, bortlePulledAt
    }

    /// Decodes a place; files written before the automatic-class fields existed decode with them unset.
    /// - Parameter decoder: The decoder to read from.
    /// - Throws: `DecodingError` when a required key is missing or malformed.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        coordinate = try container.decode(Coordinate.self, forKey: .coordinate)
        isCurrentLocation = try container.decode(Bool.self, forKey: .isCurrentLocation)
        bortle = try container.decodeIfPresent(Int.self, forKey: .bortle)
        bortleIsAutomatic = try container.decodeIfPresent(Bool.self, forKey: .bortleIsAutomatic) ?? false
        bortlePulledAt = try container.decodeIfPresent(Coordinate.self, forKey: .bortlePulledAt)
    }

    /// The Bortle classes a place can have.
    public static let bortleClasses = 1...9
}
