import AstroForecastKit
import Foundation
import Observation
import OSLog
import SwiftUI

/// The user's saved places plus the device's current location, persisted as JSON on every change.
@MainActor @Observable
final class PlaceStore {
    private(set) var saved: [Place] = []
    private(set) var current: Place?

    @ObservationIgnored private let fileURL: URL

    private struct Snapshot: Codable {
        var saved: [Place]
        var current: Place?
    }

    init(fileURL: URL) {
        self.fileURL = fileURL
        // A missing or unreadable file (including out-of-range coordinates) starts empty.
        if let data = try? Data(contentsOf: fileURL),
           let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            saved = snapshot.saved
            current = snapshot.current
        }
    }

    func add(_ place: Place) {
        saved.append(place)
        persist()
    }

    /// The saved place whose coordinate matches `coordinate` when both are rounded to 2 places (about 1 km).
    func savedPlace(near coordinate: Coordinate) -> Place? {
        let key = coordinate.rounded(toPlaces: 2)
        return saved.first { $0.coordinate.rounded(toPlaces: 2) == key }
    }

    func rename(id: UUID, to name: String) {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[index].name = name
        persist()
    }

    func move(from source: IndexSet, to destination: Int) {
        saved.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func delete(id: UUID) {
        saved.removeAll { $0.id == id }
        persist()
    }

    /// Stores the location rounded to 2 places (about 1 km), keeping the same id so a selection survives.
    func updateCurrentLocation(_ coordinate: Coordinate, name: String) {
        current = Place(
            id: current?.id ?? UUID(), name: name,
            coordinate: coordinate.rounded(toPlaces: 2), isCurrentLocation: true
        )
        persist()
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(Snapshot(saved: saved, current: current))
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Logger(subsystem: "io.github.dewmercer.AstroForecast", category: "PlaceStore")
                .error("Could not save places: \(error.localizedDescription, privacy: .public)")
        }
    }
}
