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

    /// Rounds both components to the given number of decimal places.
    public func rounded(toPlaces places: Int) -> Coordinate {
        let scale = pow(10.0, Double(places))
        return Coordinate(
            latitude: (latitude * scale).rounded() / scale,
            longitude: (longitude * scale).rounded() / scale
        )!
    }
}
