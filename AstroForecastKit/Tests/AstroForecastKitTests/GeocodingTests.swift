// AstroForecastKit/Tests/AstroForecastKitTests/GeocodingTests.swift
//
// Purpose:
//   Tests for place search requests and result decoding.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Geocoding.
struct GeocodingTests {
    /// Reads a JSON fixture bundled with the tests.
    /// - Parameter name: The fixture's file name, without the extension.
    /// - Returns: The file's contents.
    /// - Throws: An error when the fixture file is missing or unreadable.
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    /// Test: Geocoding paris french.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func geocodingParisFrench() throws {
        let results = try GeocodingDecoder.results(from: fixture("geocoding-paris-fr"))
        let first = try #require(results.first)
        #expect(first.country == "France")
        #expect(first.displayName.contains("Paris"))
    }

    /// Test: Geocoding empty is empty array.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func geocodingEmptyIsEmptyArray() throws {
        #expect(try GeocodingDecoder.results(from: fixture("geocoding-empty")).isEmpty)
    }

    /// Test: Geocoding urlencodes query.
    @Test func geocodingURLEncodesQuery() {
        let url = GeocodingRequest.url(query: "São Paulo", languageCode: "pt")
        let string = url.absoluteString
        #expect(string.contains("S%C3%A3o%20Paulo"))
        #expect(string.contains("language=pt"))
        #expect(string.contains("count=10"))
        #expect(string.contains("format=json"))
    }

    /// Test: Display name skips nils.
    @Test func displayNameSkipsNils() {
        let result = GeocodingResult(id: 1, name: "X", admin1: nil, country: "Y",
                                     coordinate: Coordinate(latitude: 0, longitude: 0)!)
        #expect(result.displayName == "X, Y")
    }

    /// Test: Skips results with bad coordinates.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func skipsResultsWithBadCoordinates() throws {
        let json = #"{"results":[{"id":1,"name":"A"},{"id":2,"name":"B","latitude":95,"longitude":0},{"id":3,"name":"C","latitude":1,"longitude":2}]}"#
        let results = try GeocodingDecoder.results(from: Data(json.utf8))
        #expect(results.map(\.id) == [3])
    }
}
