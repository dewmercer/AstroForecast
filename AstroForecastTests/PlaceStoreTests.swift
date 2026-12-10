import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

@MainActor
struct PlaceStoreTests {
    private let fileURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("PlaceStoreTests-\(UUID().uuidString)")
        .appendingPathComponent("places.json")

    private func place(_ name: String, _ lat: Double, _ lon: Double) -> Place {
        Place(name: name, coordinate: Coordinate(latitude: lat, longitude: lon)!)
    }

    @Test func findsSavedPlaceWithinAboutOneKilometre() {
        let store = PlaceStore(fileURL: fileURL)
        let paris = place("Paris", 48.8566, 2.3522)
        store.add(paris)
        #expect(store.savedPlace(near: Coordinate(latitude: 48.8571, longitude: 2.3519)!)?.id == paris.id)
        #expect(store.savedPlace(near: Coordinate(latitude: 48.90, longitude: 2.35)!) == nil)
    }

    @Test func persistsAcrossInstances() {
        let store = PlaceStore(fileURL: fileURL)
        let paris = place("Paris", 48.85, 2.35)
        store.add(paris)
        store.add(place("Oslo", 59.91, 10.75))
        store.rename(id: paris.id, to: "Home")
        store.updateCurrentLocation(Coordinate(latitude: 51.5, longitude: -0.12)!, name: "London")

        let reloaded = PlaceStore(fileURL: fileURL)
        #expect(reloaded.saved == store.saved)
        #expect(reloaded.saved.map(\.name) == ["Home", "Oslo"])
        #expect(reloaded.current == store.current)
        #expect(reloaded.current?.name == "London")
    }

    @Test func currentLocationRounded() {
        let store = PlaceStore(fileURL: fileURL)
        store.updateCurrentLocation(Coordinate(latitude: 51.50735, longitude: -0.12776)!, name: "London")
        #expect(store.current?.coordinate == Coordinate(latitude: 51.51, longitude: -0.13))
        #expect(store.current?.isCurrentLocation == true)

        let firstID = store.current?.id
        store.updateCurrentLocation(Coordinate(latitude: 48.8566, longitude: 2.3522)!, name: "Paris")
        #expect(store.current?.id == firstID)
        #expect(store.current?.coordinate == Coordinate(latitude: 48.86, longitude: 2.35))
        #expect(store.current?.name == "Paris")
    }

    @Test func reorderAndDelete() {
        let store = PlaceStore(fileURL: fileURL)
        let a = place("A", 10, 10), b = place("B", 20, 20), c = place("C", 30, 30)
        [a, b, c].forEach(store.add)

        store.move(from: IndexSet(integer: 0), to: 3)
        #expect(store.saved.map(\.name) == ["B", "C", "A"])

        store.delete(id: b.id)
        #expect(store.saved.map(\.name) == ["C", "A"])

        #expect(PlaceStore(fileURL: fileURL).saved.map(\.name) == ["C", "A"])
    }

    @Test func missingOrCorruptFileStartsEmpty() throws {
        #expect(PlaceStore(fileURL: fileURL).saved.isEmpty)

        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let outOfRange = """
            {"saved":[{"id":"8E1D3F2A-0000-0000-0000-000000000000","name":"X",\
            "coordinate":{"latitude":95,"longitude":0},"isCurrentLocation":false}]}
            """
        try Data(outOfRange.utf8).write(to: fileURL)
        let store = PlaceStore(fileURL: fileURL)
        #expect(store.saved.isEmpty)
        #expect(store.current == nil)
    }
}
