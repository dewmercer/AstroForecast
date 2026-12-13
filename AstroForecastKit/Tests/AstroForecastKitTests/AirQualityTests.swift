// AstroForecastKit/Tests/AstroForecastKitTests/AirQualityTests.swift
//
// Purpose:
//   Tests for the air-quality request and its aerosol optical depth decoding.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Air Quality.
struct AirQualityTests {
    /// Reads a JSON fixture bundled with the tests.
    /// - Parameter name: The fixture's file name, without the extension.
    /// - Returns: The file's contents.
    /// - Throws: An error when the fixture file is missing or unreadable.
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    /// Test: Url contains required parameters.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func urlContainsRequiredParameters() throws {
        let url = AirQualityRequest.url(for: Coordinate(latitude: 51.51, longitude: -0.13)!)
        let query = try #require(url.query)
        #expect(url.host == "air-quality-api.open-meteo.com")
        #expect(query.contains("hourly=aerosol_optical_depth"))
        #expect(query.contains("forecast_days=5"))
        #expect(query.contains("timeformat=unixtime"))
        #expect(query.contains("timezone=auto"))
        #expect(query.contains("latitude=51.50&"))
    }

    /// To the 0.05° forecast grid (about 5 km).
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func coordinatesRoundedToTheForecastGrid() throws {
        let url = AirQualityRequest.url(for: Coordinate(latitude: 51.507412, longitude: -0.127758)!)
        let query = try #require(url.query)
        #expect(query.contains("latitude=51.50&longitude=-0.15"))
    }

    /// Test: Tiny coordinates avoid scientific notation.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func tinyCoordinatesAvoidScientificNotation() throws {
        let url = AirQualityRequest.url(for: Coordinate(latitude: 0.00001, longitude: -0.00001)!)
        let query = try #require(url.query)
        #expect(query.contains("latitude=0.00&longitude=0.00&"))
        #expect(!query.lowercased().contains("e-"))
    }

    /// Test: Decodes aod.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func decodesAOD() throws {
        let aod = try AirQualityDecoder.aerosolOpticalDepth(from: fixture("air-quality-london"))
        #expect(!aod.isEmpty)
        #expect(aod.values.allSatisfy { $0 >= 0 })
    }

    /// Test: Skips nulls.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func skipsNulls() throws {
        let json = #"{"hourly":{"time":[0,3600,7200],"aerosol_optical_depth":[0.1,null,0.3]}}"#
        let aod = try AirQualityDecoder.aerosolOpticalDepth(from: Data(json.utf8))
        #expect(aod.count == 2)
        #expect(aod[Date(timeIntervalSince1970: 3600)] == nil)
    }
}
