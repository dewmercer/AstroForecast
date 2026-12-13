// AstroForecastKit/Tests/AstroForecastKitTests/WatchSnapshotTests.swift
//
// Purpose:
//   Tests for the watch snapshot and its WatchConnectivity encoding.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Test suite: Watch snapshot tests.
@Suite struct WatchSnapshotTests {
    /// A snapshot with a current location and one saved, selected place.
    /// - Parameter version: The format version; 1 by default.
    /// - Returns: The snapshot.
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
            nightRating: NightRatingOptions(windows: [ObservationWindow(startHour: 21, endHour: 3)], ignoreTwilight: true),
            clockKey: "twelveHour",
            weatherModelKey: "gfs_seamless",
            version: version
        )
    }

    /// Test: Round trips through context.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func roundTripsThroughContext() throws {
        let snapshot = sample()
        let context = try snapshot.encoded()
        #expect(context.keys.sorted() == ["snapshot"])
        #expect(WatchSnapshot(context: context) == snapshot)
    }

    /// Test: Rejects missing or corrupt context.
    @Test func rejectsMissingOrCorruptContext() {
        #expect(WatchSnapshot(context: [:]) == nil)
        #expect(WatchSnapshot(context: ["snapshot": "nope"]) == nil)
        #expect(WatchSnapshot(context: ["snapshot": Data("{}".utf8)]) == nil)
    }

    /// A phone without the clock setting sends no `clockKey`: the watch follows its own clock.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func readsSnapshotWithoutClock() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sample())) as! [String: Any]
        json.removeValue(forKey: "clockKey")
        let context: [String: Any] = ["snapshot": try JSONSerialization.data(withJSONObject: json)]
        let snapshot = try #require(WatchSnapshot(context: context))
        #expect(snapshot.clockKey == nil)
        #expect(snapshot.weatherModelKey == "gfs_seamless")
        #expect(snapshot.speedUnitKey == "kn")
    }

    /// Test: Rejects newer version.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func rejectsNewerVersion() throws {
        #expect(WatchSnapshot(context: try sample(version: 2).encoded()) == nil)
    }
}
