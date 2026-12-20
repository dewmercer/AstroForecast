// AstroForecastTests/PlaceStoreTests.swift
//
// Purpose:
//   Tests for the place store: saving, loading, ordering and the current location.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Tests for Place Store.
@MainActor
struct PlaceStoreTests {
    /// A unique places file.
    private let fileURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("PlaceStoreTests-\(UUID().uuidString)")
        .appendingPathComponent("places.json")

    /// - Parameters:
    ///   - name: The name.
    ///   - lat: The latitude.
    ///   - lon: The longitude.
    /// - Returns: The place.
    private func place(_ name: String, _ lat: Double, _ lon: Double) -> Place {
        Place(name: name, coordinate: Coordinate(latitude: lat, longitude: lon)!)
    }

    /// Test: Finds saved place within about one kilometre.
    @Test func findsSavedPlaceWithinAboutOneKilometre() {
        let store = PlaceStore(fileURL: fileURL)
        let paris = place("Paris", 48.8566, 2.3522)
        store.add(paris)
        #expect(store.savedPlace(near: Coordinate(latitude: 48.8571, longitude: 2.3519)!)?.id == paris.id)
        #expect(store.savedPlace(near: Coordinate(latitude: 48.90, longitude: 2.35)!) == nil)
    }

    /// Test: Setting a class by hand marks it as the user's and forgets any pull point.
    @Test func settingBortleByHandMarksItTheUsers() {
        let store = PlaceStore(fileURL: fileURL)
        let paris = Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!, bortle: 8,
                          bortleIsAutomatic: true, bortlePulledAt: Coordinate(latitude: 48.86, longitude: 2.35)!)
        store.add(paris)
        store.setBortle(id: paris.id, to: 5)
        #expect(store.saved[0].bortle == 5)
        #expect(!store.saved[0].bortleIsAutomatic)
        #expect(store.saved[0].bortlePulledAt == nil)
    }

    /// Test: An automatic class is stored on a saved place and persists.
    @Test func automaticBortleIsStoredAndPersists() {
        let store = PlaceStore(fileURL: fileURL)
        let paris = place("Paris", 48.86, 2.35)
        store.add(paris)
        store.applyAutomaticBortle(id: paris.id, bortle: 8, pulledAt: paris.coordinate)
        #expect(store.saved[0].bortle == 8)
        #expect(store.saved[0].bortleIsAutomatic)
        #expect(PlaceStore(fileURL: fileURL).saved[0].bortlePulledAt == paris.coordinate)
    }

    /// Test: An automatic class never replaces one the user set.
    @Test func automaticBortleDoesNotReplaceHandSetClass() {
        let store = PlaceStore(fileURL: fileURL)
        let paris = Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!, bortle: 3)
        store.add(paris)
        store.applyAutomaticBortle(id: paris.id, bortle: 9, pulledAt: paris.coordinate)
        #expect(store.saved[0].bortle == 3)
    }

    /// Test: Moving the current location keeps its automatic class and where it was pulled.
    @Test func currentLocationKeepsAutomaticClassWhenItMoves() {
        let store = PlaceStore(fileURL: fileURL)
        let first = Coordinate(latitude: 51.5, longitude: -0.12)!
        store.updateCurrentLocation(first, name: "London")
        let id = store.current!.id
        store.applyAutomaticBortle(id: id, bortle: 8, pulledAt: first)
        store.updateCurrentLocation(Coordinate(latitude: 51.52, longitude: -0.12)!, name: "London")
        #expect(store.current?.bortle == 8)
        #expect(store.current?.bortleIsAutomatic == true)
        #expect(store.current?.bortlePulledAt == first)
    }

    /// Test: Persists across instances.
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

    /// Test: Current location rounded.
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

    /// Test: Reorder and delete.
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

    /// Test: Missing or corrupt file starts empty.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// Test: A places file that exists but can't be read is left alone, so adding a place can't replace it.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func leavesAnUnreadablePlacesFileAlone() throws {
        PlaceStore(fileURL: fileURL).add(place("London", 51.51, -0.13))
        let before = try Data(contentsOf: fileURL)
        let manager = FileManager.default
        try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: fileURL.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fileURL.path) }
        try #require((try? Data(contentsOf: fileURL)) == nil, "the file must be unreadable for this test")

        let store = PlaceStore(fileURL: fileURL)
        #expect(store.saved.isEmpty)
        store.add(place("Paris", 48.86, 2.35))
        store.updateCurrentLocation(Coordinate(latitude: 51.5, longitude: -0.12)!, name: "Here")
        #expect(store.saved.map(\.name) == ["Paris"])

        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fileURL.path)
        #expect(try Data(contentsOf: fileURL) == before)
        #expect(PlaceStore(fileURL: fileURL).saved.map(\.name) == ["London"])
    }
}
