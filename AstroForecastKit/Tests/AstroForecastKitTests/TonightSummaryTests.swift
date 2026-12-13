// AstroForecastKit/Tests/AstroForecastKitTests/TonightSummaryTests.swift
//
// Purpose:
//   Tests for the glance summary: picking tonight, advancing and staleness.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Tonight Summary.
struct TonightSummaryTests {
    /// The base time the test nights are built from.
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    /// - Parameter time: The hour's start.
    /// - Returns: A placeholder scored hour.
    private func hour(_ time: Date) -> HourForecast {
        let weather = WeatherHour(time: time, temperature: 10, dewPoint: 5, relativeHumidity: 50,
                                  windSpeed10m: 2, windGusts10m: 4, visibility: nil, cloudCover: 0,
                                  cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:])
        let seeing = SeeingEstimate(rating: .good, arcseconds: 1...2, jetStreamSpeed: nil, maxShear: nil)
        let score = Score(rating: .good, limitingFactor: .none)
        return HourForecast(time: time, weather: weather, seeing: seeing, transparency: .good, dewRisk: false,
                            sunAltitude: -30, moonAltitude: -10, moonIllumination: 0,
                            planetary: score, deepSky: score)
    }

    /// A night window `day` days after `base`.
    /// - Parameters:
    ///   - day: Days after `base`.
    ///   - withHours: Whether it has dark hours; true by default.
    ///   - zone: The time zone identifier; UTC by default.
    /// - Returns: The night.
    private func night(day: Int, withHours: Bool = true, zone: String = "UTC") -> NightForecast {
        let start = base.addingTimeInterval(Double(day) * 86_400)
        let window = NightWindow(
            eveningDate: DateComponents(year: 2026, month: 12, day: 9 + day),
            start: start, end: start.addingTimeInterval(86_400), timeZone: TimeZone(identifier: zone)!,
            darkness: .astronomical, darkInterval: nil, darkHours: [])
        let score = NightScore(rating: .good, window: nil, limitingFactor: .none)
        return NightForecast(window: window, hours: withHours ? [hour(start.addingTimeInterval(36_000))] : [],
                             planetary: score, deepSky: score, confidence: .normal, seeingConfidence: .normal,
                             moonIlluminationAtMidnight: 0,
                             moon: MoonNight(isUpAtStart: false, events: [], illumination: nil))
    }

    /// - Parameter name: The place's name; "Home" by default.
    /// - Returns: A place.
    private func place(_ name: String = "Home") -> Place {
        Place(name: name, coordinate: Coordinate(latitude: 51, longitude: 0)!)
    }

    /// Builds a summary.
    /// - Parameters:
    ///   - nights: The nights.
    ///   - fetchedAt: The fetch time; `base` by default.
    ///   - failed: Whether the fetch failed.
    ///   - now: The current time; `base` by default.
    ///   - place: The place; `place()` by default.
    /// - Returns: The summary, or nil.
    private func make(_ nights: [NightForecast], fetchedAt: Date? = nil, failed: Bool = false,
                      now: Date? = nil, place: Place? = nil) -> TonightSummary? {
        TonightSummary.make(place: place ?? self.place(), nights: nights, fetchedAt: fetchedAt ?? base,
                            fetchFailed: failed, now: now ?? base)
    }

    /// Test: Uses first night with dark hours.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func usesFirstNightWithDarkHours() throws {
        let nights = [night(day: 0, withHours: false), night(day: 1), night(day: 2)]
        let summary = try #require(make(nights))
        #expect(summary.night == nights[1])
    }

    /// Test: Next nights are the two after.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func nextNightsAreTheTwoAfter() throws {
        let nights = (0..<5).map { night(day: $0) }
        let summary = try #require(make(nights))
        #expect(summary.night == nights[0])
        #expect(summary.nextNights == [nights[1], nights[2]])
    }

    /// Test: No dark night gives nil.
    @Test func noDarkNightGivesNil() {
        #expect(make([night(day: 0, withHours: false), night(day: 1, withHours: false)]) == nil)
        #expect(make([]) == nil)
    }

    /// Test: Stale only when fetch failed and older than six hours.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func staleOnlyWhenFetchFailedAndOlderThanSixHours() throws {
        let nights = [night(day: 0)]
        let now = base.addingTimeInterval(100_000)
        let old = try #require(make(nights, fetchedAt: now.addingTimeInterval(-(6 * 3600 + 1)), failed: true, now: now))
        #expect(old.isStale)
        let recent = try #require(make(nights, fetchedAt: now.addingTimeInterval(-5 * 3600), failed: true, now: now))
        #expect(!recent.isStale)
        let fine = try #require(make(nights, fetchedAt: now.addingTimeInterval(-10 * 3600), failed: false, now: now))
        #expect(!fine.isStale)
    }

    /// Test: Place zone is kept.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func placeZoneIsKept() throws {
        let p = place("Sydney")
        let summary = try #require(make([night(day: 0, zone: "Australia/Sydney")], place: p))
        #expect(summary.timeZone.identifier == "Australia/Sydney")
        #expect(summary.placeID == p.id && summary.placeName == "Sydney")
    }

    /// After dawn, the next night with dark hours becomes tonight, keeping the fetch time and freshness, and the
    /// medium widget still gets two following nights while the forecast has them.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func advancedMovesToTheNextDarkNight() throws {
        let nights = (0..<5).map { night(day: $0) }
        let summary = try #require(make(nights, fetchedAt: base.addingTimeInterval(-7 * 3600), failed: true))
        #expect(summary.nextNights == [nights[1], nights[2]])
        let next = try #require(summary.advanced())
        #expect(next.night == nights[1] && next.nextNights == [nights[2], nights[3]])
        #expect(next.fetchedAt == summary.fetchedAt && next.isStale && summary.isStale)
        #expect(next.placeID == summary.placeID && next.timeZone == summary.timeZone)
        let third = try #require(next.advanced())
        #expect(third.night == nights[2] && third.nextNights == [nights[3], nights[4]])
        let fourth = try #require(third.advanced())
        #expect(fourth.night == nights[3] && fourth.nextNights == [nights[4]])
        let last = try #require(fourth.advanced())
        #expect(last.night == nights[4] && last.nextNights.isEmpty)
        #expect(last.advanced() == nil)
    }

    /// A later night without dark hours (the midnight sun) is skipped.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func advancedSkipsNightsWithoutDarkHours() throws {
        let nights = [night(day: 0), night(day: 1, withHours: false), night(day: 2)]
        let next = try #require(make(nights)?.advanced())
        #expect(next.night == nights[2] && next.nextNights.isEmpty)
        #expect(make([night(day: 0), night(day: 1, withHours: false)])?.advanced() == nil)
    }

    /// Once the cache passes the stale age, a summary can be shown as stale without rebuilding it.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func markedStaleChangesOnlyTheFlag() throws {
        let fresh = try #require(make([night(day: 0), night(day: 1)]))
        let stale = fresh.markedStale()
        #expect(stale.isStale && !fresh.isStale)
        #expect(stale.night == fresh.night && stale.nextNights == fresh.nextNights)
        #expect(stale.fetchedAt == fresh.fetchedAt && stale.placeID == fresh.placeID)
        #expect(TonightSummary.staleAfter == 6 * 3600)
    }
}
