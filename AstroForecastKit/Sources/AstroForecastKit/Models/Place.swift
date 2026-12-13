// AstroForecastKit/Sources/AstroForecastKit/Models/Place.swift
//
// Purpose:
//   A place the user forecasts for (a saved place or the current location), with its name, coordinate
//   and optional Bortle class, which is either the user's own choice or an automatic estimate.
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
    /// The sky's Bortle class in use, 1 (darkest) to 9 (inner city), or nil when unknown. It caps deep sky. The
    /// user's choice when `bortleIsManual`, otherwise `estimatedBortle`.
    public private(set) var bortle: Int?
    /// The Bortle class estimated from light pollution data for this coordinate, or nil when not looked up yet.
    /// Kept when the user overrides it, so they can go back to it.
    public private(set) var estimatedBortle: Int?
    /// True when the user chose the Bortle class themselves (a class or "Not set"): an estimate never replaces it.
    public private(set) var bortleIsManual: Bool

    /// Creates a place.
    /// - Parameters:
    ///   - id: Its identity; a new one by default.
    ///   - name: The name shown for it.
    ///   - coordinate: Where it is.
    ///   - isCurrentLocation: True for the device's current location.
    ///   - bortle: The user's Bortle class (1...9), or nil when unknown. A class given here counts as the user's.
    ///   - estimatedBortle: The automatic estimate (1...9), or nil.
    ///   - bortleIsManual: Whether the user chose the class; by default, when `bortle` is given.
    public init(id: UUID = UUID(), name: String, coordinate: Coordinate, isCurrentLocation: Bool = false,
                bortle: Int? = nil, estimatedBortle: Int? = nil, bortleIsManual: Bool? = nil) {
        self.id = id
        self.name = name
        self.coordinate = coordinate
        self.isCurrentLocation = isCurrentLocation
        self.estimatedBortle = estimatedBortle.map(Self.clampedBortle)
        self.bortleIsManual = bortleIsManual ?? (bortle != nil)
        self.bortle = self.bortleIsManual ? bortle.map(Self.clampedBortle) : self.estimatedBortle
    }

    /// The Bortle classes a place can have.
    public static let bortleClasses = 1...9

    /// - Parameter bortle: A Bortle class.
    /// - Returns: The class clamped to 1–9.
    public static func clampedBortle(_ bortle: Int) -> Int {
        min(max(bortle, bortleClasses.lowerBound), bortleClasses.upperBound)
    }

    /// True when no estimate has been looked up and the user hasn't chosen a class, so one should be.
    public var needsBortleEstimate: Bool { !bortleIsManual && estimatedBortle == nil }

    /// The user chooses a class, or with nil "Not set": it wins over any estimate, now and later.
    /// - Parameter bortle: The class (clamped to 1–9), or nil.
    public mutating func chooseBortle(_ bortle: Int?) {
        bortleIsManual = true
        self.bortle = bortle.map(Self.clampedBortle)
    }

    /// The user goes back to the automatic estimate (which may still be unknown).
    public mutating func useEstimatedBortle() {
        bortleIsManual = false
        bortle = estimatedBortle
    }

    /// Stores a new estimate; it becomes the class in use unless the user chose one.
    /// - Parameter estimate: The estimated class (clamped to 1–9), or nil to forget it.
    public mutating func setEstimatedBortle(_ estimate: Int?) {
        estimatedBortle = estimate.map(Self.clampedBortle)
        if !bortleIsManual { bortle = estimatedBortle }
    }

    /// The stored fields.
    private enum CodingKeys: String, CodingKey {
        case id, name, coordinate, isCurrentLocation, bortle, estimatedBortle, bortleIsManual
    }

    /// Decodes a place. Files from before automatic estimates have no `bortleIsManual`: a class stored there was
    /// the user's own, and a place without one gets an estimate.
    /// - Parameter decoder: The decoder.
    /// - Throws: A decoding error.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            coordinate: try container.decode(Coordinate.self, forKey: .coordinate),
            isCurrentLocation: try container.decode(Bool.self, forKey: .isCurrentLocation),
            bortle: try container.decodeIfPresent(Int.self, forKey: .bortle),
            estimatedBortle: try container.decodeIfPresent(Int.self, forKey: .estimatedBortle),
            bortleIsManual: try container.decodeIfPresent(Bool.self, forKey: .bortleIsManual)
        )
    }

    /// Encodes a place. `bortle` is kept as the class in use, so readers that don't know about estimates still
    /// score with it.
    /// - Parameter encoder: The encoder.
    /// - Throws: An encoding error.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(coordinate, forKey: .coordinate)
        try container.encode(isCurrentLocation, forKey: .isCurrentLocation)
        try container.encodeIfPresent(bortle, forKey: .bortle)
        try container.encodeIfPresent(estimatedBortle, forKey: .estimatedBortle)
        try container.encode(bortleIsManual, forKey: .bortleIsManual)
    }
}
