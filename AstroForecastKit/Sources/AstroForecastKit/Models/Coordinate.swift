import Foundation

public struct Coordinate: Codable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init?(latitude: Double, longitude: Double) {
        guard (-90.0...90.0).contains(latitude), (-180.0...180.0).contains(longitude) else {
            return nil
        }
        self.latitude = latitude
        self.longitude = longitude
    }

    private enum CodingKeys: String, CodingKey {
        case latitude, longitude
    }

    /// Decodes with the same range validation as `init?(latitude:longitude:)`.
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
    public func rounded(toPlaces places: Int) -> Coordinate {
        let scale = pow(10.0, Double(places))
        return Coordinate(
            latitude: (latitude * scale).rounded() / scale,
            longitude: (longitude * scale).rounded() / scale
        )!
    }
}
