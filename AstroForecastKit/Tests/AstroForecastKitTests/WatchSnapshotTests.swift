import Foundation
import Testing
@testable import AstroForecastKit

@Suite struct WatchSnapshotTests {
    private func sample(version: Int = 1) -> WatchSnapshot {
        let id = UUID()
        return WatchSnapshot(
            current: Place(name: "Here", coordinate: Coordinate(latitude: 51.5, longitude: -0.1)!, isCurrentLocation: true),
            saved: [Place(id: id, name: "Dark site", coordinate: Coordinate(latitude: 54.0, longitude: -2.0)!)],
            selectedPlaceID: id,
            temperatureUnitKey: "F",
            speedUnitKey: "kn",
            timeDisplayUTC: true,
            ignoreMoonForDeepSky: true,
            version: version
        )
    }

    @Test func roundTripsThroughContext() throws {
        let snapshot = sample()
        let context = try snapshot.encoded()
        #expect(context.keys.sorted() == ["snapshot"])
        #expect(WatchSnapshot(context: context) == snapshot)
    }

    @Test func rejectsMissingOrCorruptContext() {
        #expect(WatchSnapshot(context: [:]) == nil)
        #expect(WatchSnapshot(context: ["snapshot": "nope"]) == nil)
        #expect(WatchSnapshot(context: ["snapshot": Data("{}".utf8)]) == nil)
    }

    @Test func rejectsNewerVersion() throws {
        #expect(WatchSnapshot(context: try sample(version: 2).encoded()) == nil)
    }
}
