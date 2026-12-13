// AstroForecastKit/Tests/AstroForecastKitTests/ModelsTests.swift
//
// Purpose:
//   Tests for the basic models: coordinates, places and ratings.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Test: Coordinate rejects out of range.
@Test func coordinateRejectsOutOfRange() {
    #expect(Coordinate(latitude: 91, longitude: 0) == nil)
    #expect(Coordinate(latitude: 0, longitude: -180.5) == nil)
}

/// Test: Coordinate rounds to1km.
@Test func coordinateRoundsTo1km() {
    #expect(Coordinate(latitude: 51.50735, longitude: -0.12776)!.forecastGrid
        == Coordinate(latitude: 51.50, longitude: -0.15))
    #expect(Coordinate(latitude: -33.874, longitude: 151.226)!.forecastGrid
        == Coordinate(latitude: -33.85, longitude: 151.25))
    #expect(Coordinate(latitude: 51.48, longitude: -0.001)!.forecastGrid.longitude.sign == .plus)
    #expect(Coordinate(latitude: 51.50735, longitude: -0.12776)!.rounded(toPlaces: 2)
        == Coordinate(latitude: 51.51, longitude: -0.13))
}

/// Test: Coordinate decoding rejects out of range.
/// - Throws: Any error from the code under test or its fixtures, which fails the test.
@Test func coordinateDecodingRejectsOutOfRange() throws {
    let decoder = JSONDecoder()
    let valid = try decoder.decode(Coordinate.self, from: Data(#"{"latitude":51.5,"longitude":-0.13}"#.utf8))
    #expect(valid == Coordinate(latitude: 51.5, longitude: -0.13))
    #expect(throws: DecodingError.self) {
        _ = try decoder.decode(Coordinate.self, from: Data(#"{"latitude":91,"longitude":0}"#.utf8))
    }
    #expect(throws: DecodingError.self) {
        _ = try decoder.decode(Coordinate.self, from: Data(#"{"latitude":0,"longitude":-180.5}"#.utf8))
    }
}

/// Test: Rating clamping.
@Test func ratingClamping() {
    #expect(Rating(clamping: 0.2) == .bad)
    #expect(Rating(clamping: 3.5) == .good)
    #expect(Rating(clamping: 9) == .excellent)
    #expect(Rating.good - 5 == .bad)
    #expect(Rating.good + 3 == .excellent)
}

/// Test: Rating clamping non finite.
@Test func ratingClampingNonFinite() {
    #expect(Rating(clamping: .nan) == .bad)
    #expect(Rating(clamping: .infinity) == .bad)
    #expect(Rating(clamping: -.infinity) == .bad)
}
