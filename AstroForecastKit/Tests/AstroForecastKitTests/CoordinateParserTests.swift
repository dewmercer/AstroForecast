// AstroForecastKit/Tests/AstroForecastKitTests/CoordinateParserTests.swift
//
// Purpose:
//   Tests for parsing typed coordinates: accepted forms and rejected input.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Testing
@testable import AstroForecastKit

/// One accepted input and the coordinate it must parse to.
struct ParseCase: Sendable, CustomStringConvertible {
    /// The text typed.
    let input: String
    /// The expected latitude.
    let lat: Double
    /// The expected longitude.
    let lon: Double
    /// The input, as the test's name.
    var description: String { input }
}

/// Inputs the parser must accept.
private let accepted: [ParseCase] = [
    .init(input: "51.5074, -0.1278", lat: 51.5074, lon: -0.1278),
    .init(input: "51.5074 -0.1278", lat: 51.5074, lon: -0.1278),
    .init(input: "48,8566; 2,3522", lat: 48.8566, lon: 2.3522),
    .init(input: "48,8566 2,3522", lat: 48.8566, lon: 2.3522),
    .init(input: "48,8566, 2,3522", lat: 48.8566, lon: 2.3522),
    .init(input: "33.8688 S, 151.2093 E", lat: -33.8688, lon: 151.2093),
    .init(input: "33.8688 s, 151.2093 e", lat: -33.8688, lon: 151.2093),
    .init(input: "N 40° 26.767' W 79° 58.933'", lat: 40.44612, lon: -79.98222),
    .init(input: "51°30'26\"N 0°7'39\"W", lat: 51.50722, lon: -0.1275),
    .init(input: "40°26′46″N 79°58′56″W", lat: 40.44611, lon: -79.98222),
    .init(input: "151.2093 E 33.8688 S", lat: -33.8688, lon: 151.2093),
    // Pasted text: no-break space (U+00A0) and thin space (U+2009) as separators.
    .init(input: "51.5074,\u{00A0}-0.1278", lat: 51.5074, lon: -0.1278),
    .init(input: "40°\u{2009}26.767′\u{2009}N\u{00A0}79°\u{2009}58.933′\u{2009}W", lat: 40.44612, lon: -79.98222),
]

/// Inputs the parser must reject.
private let rejected: [String] = [
    "91, 0", "0, 181", "Paris", "", "51.5", "51°70'N 0°W",
    "-33 S, 151 E", "151 E, 33 S, 5 N", "51.5.3, 2", "40 N, 50 N",
]

/// Test: Parses accepted forms.
/// - Throws: Any error from the code under test or its fixtures, which fails the test.
@Test(arguments: accepted)
/// - Parameter c: The case.
func parsesAcceptedForms(_ c: ParseCase) throws {
    let result = try #require(CoordinateParser.parse(c.input))
    #expect(abs(result.latitude - c.lat) < 1e-4)
    #expect(abs(result.longitude - c.lon) < 1e-4)
}

/// Test: Rejects invalid input.
@Test(arguments: rejected)
/// - Parameter text: The input.
func rejectsInvalidInput(_ text: String) {
    #expect(CoordinateParser.parse(text) == nil)
}
