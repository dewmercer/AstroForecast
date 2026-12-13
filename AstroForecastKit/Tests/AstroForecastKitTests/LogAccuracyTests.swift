// AstroForecastKit/Tests/AstroForecastKitTests/LogAccuracyTests.swift
//
// Purpose:
//   Tests for comparing the forecast with logged observations.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Log Accuracy.
struct LogAccuracyTests {
    /// A log entry with these forecast and observed ratings.
    /// - Parameters:
    ///   - planetary: The planetary forecast.
    ///   - seeing: The observed seeing.
    ///   - deepSky: The deep-sky forecast.
    ///   - transparency: The observed transparency.
    /// - Returns: The entry.
    private func entry(planetary: Rating? = nil, seeing: Rating? = nil, deepSky: Rating? = nil,
                       transparency: Rating? = nil) -> LogEntry {
        LogEntry(date: Date(timeIntervalSince1970: 0), placeName: "Home", forecastPlanetary: planetary,
                 forecastDeepSky: deepSky, seeing: seeing, transparency: transparency,
                 modified: Date(timeIntervalSince1970: 0))
    }

    /// Planetary is compared with the seeing you rated, deep sky with the transparency; only nights with both.
    @Test func comparesEachScoreWithWhatWasSeen() {
        let entries = [
            entry(planetary: .good, seeing: .good, deepSky: .excellent, transparency: .fair),
            entry(planetary: .excellent, seeing: .fair, deepSky: .good, transparency: .fair),
            entry(planetary: .fair, seeing: .good),
            entry(planetary: .good),                       // no seeing rated: not compared
            entry(seeing: .poor),                          // no forecast: not compared
        ]
        let accuracy = LogAccuracy.compute(entries)
        #expect(accuracy.map(\.kind) == [.planetary, .deepSky])
        let planetary = accuracy[0]
        #expect(planetary.count == 3 && planetary.exact == 1 && planetary.withinOne == 2)
        #expect(abs(planetary.bias - 1.0 / 3) < 1e-9)  // +0, +2, -1
        let deepSky = accuracy[1]
        #expect(deepSky.count == 2 && deepSky.exact == 0 && deepSky.withinOne == 1 && deepSky.bias == 1.5)
        #expect(deepSky.runsHigh && !deepSky.runsLow && !planetary.runsHigh && !planetary.runsLow)
    }

    /// Test: Nothing to compare is empty.
    @Test func nothingToCompareIsEmpty() {
        #expect(LogAccuracy.compute([entry(planetary: .good), entry(transparency: .bad)]).isEmpty)
    }
}
