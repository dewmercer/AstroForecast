import AstroForecastKit
import Foundation

/// The saved places and the current location as stored in `places.json`. `PlaceStore` reads and writes
/// it; the widgets only read it.
struct PlacesSnapshot: Codable, Equatable, Sendable {
    var saved: [Place]
    var current: Place?

    /// The file's places, or nil when it is missing or unreadable (including out-of-range coordinates).
    static func read(from url: URL) -> PlacesSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PlacesSnapshot.self, from: data)
    }
}
