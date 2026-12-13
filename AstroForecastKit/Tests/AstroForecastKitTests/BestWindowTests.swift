// AstroForecastKit/Tests/AstroForecastKitTests/BestWindowTests.swift
//
// Purpose:
//   Tests for finding a night's best window of hours.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Best Window.
struct BestWindowTests {
    /// The first hour's start.
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// Consecutive hours from `t0` with these ratings.
    /// - Parameter values: Each hour's rating raw value.
    /// - Returns: The hours.
    private func hours(_ values: [Int]) -> [(time: Date, rating: Rating)] {
        values.enumerated().map { (t0.addingTimeInterval(Double($0.offset) * 3600), Rating(rawValue: $0.element)!) }
    }

    /// A window as hour offsets from `t0`.
    /// - Parameter interval: The window.
    /// - Returns: The offsets of its hours.
    private func hourSpan(_ interval: DateInterval) -> [Int] {
        [Int(interval.start.timeIntervalSince(t0) / 3600), Int(interval.end.timeIntervalSince(t0) / 3600)]
    }

    /// Test: Prefers two hour run over single peak.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func prefersTwoHourRunOverSinglePeak() throws {
        let result = try #require(BestWindow.find(hours([3, 5, 3, 4, 4, 4, 2])))
        #expect(result.rating == .good)
        #expect(hourSpan(result.interval) == [3, 6])
    }

    /// Test: Longest run wins.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func longestRunWins() throws {
        let result = try #require(BestWindow.find(hours([4, 4, 2, 4, 4, 4])))
        #expect(result.rating == .good)
        #expect(hourSpan(result.interval) == [3, 6])
    }

    /// Test: Earliest on tie.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func earliestOnTie() throws {
        let result = try #require(BestWindow.find(hours([4, 4, 2, 4, 4])))
        #expect(hourSpan(result.interval) == [0, 2])
    }

    /// Test: Single hour fallback.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func singleHourFallback() throws {
        let result = try #require(BestWindow.find(hours([2, 4, 2])))
        #expect(result.rating == .good)
        #expect(hourSpan(result.interval) == [1, 2])
    }

    /// Test: Gaps break runs.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func gapsBreakRuns() throws {
        let input: [(time: Date, rating: Rating)] = [
            (t0, .good), (t0.addingTimeInterval(7200), .good),
        ]
        let result = try #require(BestWindow.find(input))
        #expect(hourSpan(result.interval) == [0, 1])
    }

    /// Test: Empty is nil.
    @Test func emptyIsNil() {
        #expect(BestWindow.find([]) == nil)
    }
}
