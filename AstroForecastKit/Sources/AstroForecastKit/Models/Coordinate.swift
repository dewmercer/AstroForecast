// AstroForecastKit/Sources/AstroForecastKit/Models/Coordinate.swift
//
// Purpose:
//   A validated latitude and longitude pair. It rejects out-of-range values when created or decoded,
//   and provides the 0.05° forecast grid used as the weather request and cache key.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// A point on Earth in decimal degrees, always within range: latitude -90...90, longitude -180...180.
public struct Coordinate: Codable, Hashable, Sendable {
    /// Degrees north of the equator (negative south), -90...90.
    public let latitude: Double
    /// Degrees east of Greenwich (negative west), -180...180.
    public let longitude: Double

    /// Creates a coordinate when both components are in range.
    /// - Parameters:
    ///   - latitude: Degrees north, -90...90.
    ///   - longitude: Degrees east, -180...180.
    /// - Returns: The coordinate, or nil when either component is out of range (or NaN).
    public init?(latitude: Double, longitude: Double) {
        guard (-90.0...90.0).contains(latitude), (-180.0...180.0).contains(longitude) else {
            return nil
        }
        self.latitude = latitude
        self.longitude = longitude
    }

    /// The JSON keys: `latitude` and `longitude`.
    private enum CodingKeys: String, CodingKey {
        case latitude, longitude
    }

    /// Decodes with the same range validation as `init?(latitude:longitude:)`.
    /// - Parameter decoder: The decoder to read `latitude` and `longitude` from.
    /// - Throws: `DecodingError` when a key is missing or not a number, or `DecodingError.dataCorrupted` when a
    ///   component is out of range.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let latitude = try container.decode(Double.self, forKey: .latitude)
        let longitude = try container.decode(Double.self, forKey: .longitude)
        guard let valid = Coordinate(latitude: latitude, longitude: longitude) else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "Coordinate out of range: \(latitude), \(longitude)"
            ))
        }
        self = valid
    }

    /// The forecast's grid: to the nearest 0.05° (about 5 km), the request and cache key for the weather, so a
    /// location that drifts by a few hundred metres reuses its forecast. `+ 0.0` turns -0.0 into 0.0, so both
    /// sides of 0° share a key.
    public var forecastGrid: Coordinate {
        Coordinate(latitude: (latitude * 20).rounded() / 20 + 0.0, longitude: (longitude * 20).rounded() / 20 + 0.0)!
    }

    /// Rounds both components to the given number of decimal places.
    /// - Parameter places: The number of decimal places to keep (0 or more).
    /// - Returns: The rounded coordinate (rounding never takes a valid coordinate out of range).
    public func rounded(toPlaces places: Int) -> Coordinate {
        let scale = pow(10.0, Double(places))
        return Coordinate(
            latitude: (latitude * scale).rounded() / scale,
            longitude: (longitude * scale).rounded() / scale
        )!
    }

    /// The great-circle distance to another point.
    /// - Parameter other: The other point.
    /// - Returns: The distance in kilometres (haversine, mean Earth radius 6371 km), 0 or more.
    public func distanceKilometres(to other: Coordinate) -> Double {
        let radius = 6371.0
        let lat1 = latitude * .pi / 180, lat2 = other.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * radius * asin(min(1, sqrt(a)))
    }
}
