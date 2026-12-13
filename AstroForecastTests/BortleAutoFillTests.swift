// AstroForecastTests/BortleAutoFillTests.swift
//
// Purpose:
//   Tests for filling in estimated Bortle classes: which places are looked up, that the user's choice is kept,
//   and that a failed lookup waits before it is tried again.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Answers with a fixed class, or fails, and counts the lookups.
private final class StubBortleLookup: BortleLookup, @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// The class answered, or nil to fail.
    private var _answer: Int?
    /// The coordinates looked up.
    private var _coordinates: [Coordinate] = []

    /// - Parameter answer: The class to answer, or nil to fail.
    init(_ answer: Int?) { _answer = answer }

    /// The class answered, or nil to fail.
    var answer: Int? {
        get { lock.withLock { _answer } }
        set { lock.withLock { _answer = newValue } }
    }

    /// The coordinates looked up, in order.
    var coordinates: [Coordinate] { lock.withLock { _coordinates } }

    /// Answers or fails.
    /// - Parameter coordinate: Where.
    /// - Returns: The class.
    /// - Throws: `URLError(.notConnectedToInternet)` without an answer.
    func estimatedBortle(at coordinate: Coordinate) async throws -> Int {
        let answer = lock.withLock { () -> Int? in
            _coordinates.append(coordinate)
            return _answer
        }
        guard let answer else { throw URLError(.notConnectedToInternet) }
        return answer
    }
}

/// Tests for Bortle auto-fill.
@MainActor
struct BortleAutoFillTests {
    /// A unique places file.
    private let fileURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("BortleAutoFillTests-\(UUID().uuidString)")
        .appendingPathComponent("places.json")

    /// - Parameters:
    ///   - name: The name.
    ///   - lat: The latitude.
    ///   - lon: The longitude.
    /// - Returns: The place.
    private func place(_ name: String, _ lat: Double, _ lon: Double) -> Place {
        Place(name: name, coordinate: Coordinate(latitude: lat, longitude: lon)!)
    }

    /// Test: Places without a class get the estimate; a place with the user's class, or "Not set", is left alone.
    @Test func fillsOnlyPlacesThatNeedIt() async {
        let store = PlaceStore(fileURL: fileURL)
        let open = place("Open", 51.51, -0.13)
        let chosen = place("Chosen", 52.2, 0.12)
        let unset = place("Unset", 53.0, -1.0)
        [open, chosen, unset].forEach(store.add)
        store.setBortle(id: chosen.id, to: 3)
        store.setBortle(id: unset.id, to: nil)
        store.updateCurrentLocation(Coordinate(latitude: 48.86, longitude: 2.35)!, name: "Paris")

        let lookup = StubBortleLookup(7)
        await BortleAutoFill(places: store, lookup: lookup).fillMissing().value

        #expect(Set(lookup.coordinates) == [open.coordinate, store.current!.coordinate])
        #expect(store.saved.map(\.bortle) == [7, 3, nil])
        #expect(store.current?.bortle == 7)
        #expect(PlaceStore(fileURL: fileURL).saved.first?.bortle == 7)
    }

    /// Test: Without a lookup (no API key), nothing is filled in.
    @Test func offWithoutLookup() async {
        let store = PlaceStore(fileURL: fileURL)
        store.add(place("Open", 51.51, -0.13))
        let fill = BortleAutoFill(places: store, lookup: nil)
        #expect(!fill.isEnabled)
        await fill.fillMissing().value
        #expect(store.saved.first?.bortle == nil)
    }

    /// Test: A failed lookup waits an hour before it is tried again.
    @Test func failedLookupWaitsBeforeRetrying() async {
        let store = PlaceStore(fileURL: fileURL)
        store.add(place("Open", 51.51, -0.13))
        let lookup = StubBortleLookup(nil)
        var now = Date(timeIntervalSince1970: 1_000_000)
        let fill = BortleAutoFill(places: store, lookup: lookup, now: { now })

        await fill.fillMissing().value
        await fill.fillMissing().value
        #expect(lookup.coordinates.count == 1)
        #expect(store.saved.first?.bortle == nil)

        lookup.answer = 5
        now += BortleAutoFill.retryInterval
        await fill.fillMissing().value
        #expect(lookup.coordinates.count == 2)
        #expect(store.saved.first?.bortle == 5)
    }

    /// Test: Once a place has its estimate, later passes don't look it up again.
    @Test func looksUpOnce() async {
        let store = PlaceStore(fileURL: fileURL)
        store.add(place("Open", 51.51, -0.13))
        let lookup = StubBortleLookup(4)
        let fill = BortleAutoFill(places: store, lookup: lookup)
        await fill.fillMissing().value
        await fill.fillMissing().value
        #expect(lookup.coordinates.count == 1)
    }

    /// Test: The menu shows automatic for an estimated place, the class for the user's, and "Not set" otherwise.
    @Test func menuChoice() {
        var p = place("Site", 51.51, -0.13)
        #expect(BortleChoice(p, offersAutomatic: true) == .automatic)
        #expect(BortleChoice(p, offersAutomatic: false) == .notSet)
        p.setEstimatedBortle(6)
        #expect(BortleChoice(p, offersAutomatic: true) == .automatic)
        p.chooseBortle(2)
        #expect(BortleChoice(p, offersAutomatic: true) == .bortle(2))
        p.chooseBortle(nil)
        #expect(BortleChoice(p, offersAutomatic: true) == .notSet)
    }
}
