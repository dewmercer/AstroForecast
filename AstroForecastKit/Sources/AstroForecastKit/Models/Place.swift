import Foundation

public struct Place: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var coordinate: Coordinate
    public var isCurrentLocation: Bool
    /// The sky's Bortle class, 1 (darkest) to 9 (inner city), when the user has set it. It caps deep sky.
    public var bortle: Int?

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
