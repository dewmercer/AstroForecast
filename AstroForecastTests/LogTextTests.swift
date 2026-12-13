// AstroForecastTests/LogTextTests.swift
//
// Purpose:
//   Tests for the observing log's text formatting.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Tests for Log Text.
struct LogTextTests {
    /// British English, 24-hour.
    private let gb = Locale(identifier: "en_GB")

    /// Test: Accuracy lines.
    @Test func accuracyLines() {
        let high = LogAccuracy(kind: .deepSky, count: 9, exact: 3, withinOne: 6, bias: 0.84)
        #expect(LogText.accuracy(high, locale: gb) == [
            "Deep sky vs your transparency", "6 of 9 nights within one step",
            "The forecast ran high by 0.8 steps on average.",
        ])
        let low = LogAccuracy(kind: .planetary, count: 4, exact: 1, withinOne: 2, bias: -1.5)
        #expect(LogText.accuracy(low, locale: gb).last == "The forecast ran low by 1.5 steps on average.")
        let even = LogAccuracy(kind: .planetary, count: 2, exact: 2, withinOne: 2, bias: 0)
        #expect(LogText.accuracy(even, locale: gb) == ["Planetary vs your seeing", "2 of 2 nights within one step"])
    }
}
