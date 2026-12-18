// AstroForecast/Places/PlaceStore.swift
//
// Purpose:
//   The app's store of saved places and the current location, saved to the shared places file on every
//   change.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Observation
import OSLog
import SwiftUI

/// The user's saved places plus the device's current location, persisted as JSON on every change.
@MainActor @Observable
final class PlaceStore {
    /// The saved places, in the user's order.
    private(set) var saved: [Place] = []
    /// The current-location place, or nil.
    private(set) var current: Place?

    /// The places file.
    @ObservationIgnored let fileURL: URL
    /// True when the places file exists but couldn't be read at launch (protected data still locked, say): it is then
    /// never written this session, so an empty list can't replace the saved places. A file that reads but doesn't
    /// decode is overwritten as before.
    @ObservationIgnored private var readFailed = false

    /// Loads the places from a file.
    /// - Parameter fileURL: The places file.
    init(fileURL: URL) {
        self.fileURL = fileURL
        // A missing or unreadable file (including out-of-range coordinates) starts empty.
        if let snapshot = PlacesSnapshot.read(from: fileURL) {
            saved = snapshot.saved
            current = snapshot.current
        } else if FileManager.default.fileExists(atPath: fileURL.path), (try? Data(contentsOf: fileURL)) == nil {
            readFailed = true
        }
    }

    /// Adds a saved place at the end.
    /// - Parameter place: The place.
    func add(_ place: Place) {
        saved.append(place)
        persist()
    }

    /// The saved place whose coordinate matches `coordinate` when both are rounded to 2 places (about 1 km).
    /// - Parameter coordinate: A coordinate.
    /// - Returns: The matching saved place, or nil.
    func savedPlace(near coordinate: Coordinate) -> Place? {
        let key = coordinate.rounded(toPlaces: 2)
        return saved.first { $0.coordinate.rounded(toPlaces: 2) == key }
    }

    /// Renames a saved place.
    /// - Parameters:
    ///   - id: The place's id.
    ///   - name: The new name.
    func rename(id: UUID, to name: String) {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[index].name = name
        persist()
    }

    /// Sets (or, with nil, clears) a saved place's Bortle class by hand: it is then the user's own, which automatic
    /// lookups never replace.
    /// - Parameters:
    ///   - id: The place's id.
    ///   - bortle: The class, clamped to 1–9, or nil.
    func setBortle(id: UUID, to bortle: Int?) {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[index].bortle = bortle.map { min(max($0, Place.bortleClasses.lowerBound), Place.bortleClasses.upperBound) }
        saved[index].bortleIsAutomatic = false
        saved[index].bortlePulledAt = nil
        persist()
    }

    /// The saved place or the current location with this id.
    /// - Parameter id: The place's id.
    /// - Returns: The place, or nil.
    func place(id: UUID) -> Place? {
        saved.first { $0.id == id } ?? (current?.id == id ? current : nil)
    }

    /// Records an automatic Bortle class on a saved place or the current location. A class the user set is left
    /// alone, and nothing happens for an unknown id.
    /// - Parameters:
    ///   - id: The place's id.
    ///   - bortle: The class found (1...9), or nil to clear an automatic class.
    ///   - pulledAt: Where it was looked up.
    func applyAutomaticBortle(id: UUID, bortle: Int?, pulledAt: Coordinate) {
        if let index = saved.firstIndex(where: { $0.id == id }) {
            saved[index] = AutoBortlePolicy.applying(bortle, pulledAt: pulledAt, to: saved[index])
        } else if let current, current.id == id {
            self.current = AutoBortlePolicy.applying(bortle, pulledAt: pulledAt, to: current)
        } else {
            return
        }
        persist()
    }

    /// Reorders the saved places.
    /// - Parameters:
    ///   - source: The positions moved.
    ///   - destination: Where they go.
    func move(from source: IndexSet, to destination: Int) {
        saved.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    /// Deletes a saved place.
    /// - Parameter id: The place's id.
    func delete(id: UUID) {
        saved.removeAll { $0.id == id }
        persist()
    }

    /// Stores the location rounded to 2 places (about 1 km), keeping the same id so a selection survives.
    /// - Parameters:
    ///   - coordinate: The device's location.
    ///   - name: Its name.
    func updateCurrentLocation(_ coordinate: Coordinate, name: String) {
        current = Place(
            id: current?.id ?? UUID(), name: name,
            coordinate: coordinate.rounded(toPlaces: 2), isCurrentLocation: true,
            bortle: current?.bortle, bortleIsAutomatic: current?.bortleIsAutomatic ?? false,
            bortlePulledAt: current?.bortlePulledAt
        )
        persist()
    }

    /// Writes the places file; a failure is logged. Does nothing when the file couldn't be read at launch.
    private func persist() {
        guard !readFailed else { return }
        do {
            let data = try JSONEncoder().encode(PlacesSnapshot(saved: saved, current: current))
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Logger(subsystem: "org.davemercer.astroforecast", category: "PlaceStore")
                .error("Could not save places: \(error.localizedDescription, privacy: .public)")
        }
    }
}
