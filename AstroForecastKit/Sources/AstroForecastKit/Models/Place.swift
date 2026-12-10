import Foundation

public struct Place: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var coordinate: Coordinate
    public var isCurrentLocation: Bool

    public init(id: UUID = UUID(), name: String, coordinate: Coordinate, isCurrentLocation: Bool = false) {
        self.id = id
        self.name = name
        self.coordinate = coordinate
        self.isCurrentLocation = isCurrentLocation
    }
}
