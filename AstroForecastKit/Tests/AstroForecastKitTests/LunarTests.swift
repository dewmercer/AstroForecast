// AstroForecastKit/Tests/AstroForecastKitTests/LunarTests.swift
//
// Purpose:
//   Tests for the Moon's position, illumination, and rise and set times against published values.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Lunar.
struct LunarTests {
    /// Converts a Julian Day back to a `Date` (treating TD as UT).
    /// - Parameter julianDay: The Julian Day.
    /// - Returns: The instant.
    private func date(julianDay: Double) -> Date {
        Date(timeIntervalSince1970: (julianDay - 2440587.5) * 86400)
    }

    /// Test: Moon meeus47a.
    @Test func moonMeeus47a() {
        let position = Lunar.equatorial(julianDay: 2448724.5)
        #expect(abs(position.rightAscension - 134.688470) < 0.05)
        #expect(abs(position.declination - 13.768368) < 0.05)
    }

    /// Test: Moon illumination meeus48a.
    @Test func moonIlluminationMeeus48a() {
        let illumination = Lunar.illumination(at: date(julianDay: 2448724.5))
        #expect(abs(illumination - 0.6786) < 0.005)
    }

    // MARK: Rise and set

    /// London.
    private let london = Coordinate(latitude: 51.51, longitude: -0.13)!
    /// Tromsø, inside the Arctic Circle.
    private let tromso = Coordinate(latitude: 69.65, longitude: 18.96)!

    /// An instant from local date and time parts.
    /// - Parameters:
    ///   - year: The year.
    ///   - month: The month.
    ///   - day: The day.
    ///   - hour: The hour.
    ///   - minute: The minute; 0 by default.
    ///   - zone: The time zone identifier; UTC by default.
    /// - Returns: The instant.
    private func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0, in zone: String = "UTC"
    ) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Noon to noon in `zone`, starting on the given evening.
    /// - Parameters:
    ///   - year: The evening's year.
    ///   - month: Its month.
    ///   - day: Its day.
    ///   - zone: The time zone identifier.
    /// - Returns: The window.
    private func night(_ year: Int, _ month: Int, _ day: Int, in zone: String) -> DateInterval {
        let start = date(year, month, day, 12, in: zone)
        return DateInterval(start: start, end: date(year, month, day + 1, 12, in: zone))
    }

    /// Source: USNO Astronomical Applications Dept., "Sun and Moon Data for One Day",
    /// https://aa.usno.navy.mil/api/rstt/oneday for 51.51° N, 0.13° W, tz 0 (London is on UT in January),
    /// fetched 2026-12-10: moonrise 2026-01-04 17:18 UT and moonset 2026-01-05 09:46 UT.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func londonRiseAndSetMatchUSNO() throws {
        let moon = Lunar.riseAndSet(in: night(2026, 1, 4, in: "Europe/London"), coordinate: london)
        #expect(!moon.isUpAtStart)
        try #require(moon.events.map(\.kind) == [.rise, .set])
        #expect(abs(moon.events[0].time.timeIntervalSince(date(2026, 1, 4, 17, 18))) <= 180)
        #expect(abs(moon.events[1].time.timeIntervalSince(date(2026, 1, 5, 9, 46))) <= 180)
        // USNO: 98% on the 4th, 94% on the 5th.
        let illumination = try #require(moon.illumination)
        #expect(illumination > 0.93 && illumination < 0.99)
        #expect(!moon.isUpAllNight && !moon.isDownAllNight)
    }

    /// Bisection pins each event to within a minute of the `Lunar.horizonAltitude` (about −0.83° topocentric) crossing.
    @Test func eventsAreWithinAMinuteOfTheCrossing() {
        let moon = Lunar.riseAndSet(in: night(2026, 1, 4, in: "Europe/London"), coordinate: london)
        for event in moon.events {
            let before = Lunar.altitude(at: event.time.addingTimeInterval(-60), coordinate: london)
            let after = Lunar.altitude(at: event.time.addingTimeInterval(60), coordinate: london)
            switch event.kind {
            case .rise: #expect(before < Lunar.horizonAltitude && after > Lunar.horizonAltitude)
            case .set: #expect(before > Lunar.horizonAltitude && after < Lunar.horizonAltitude)
            }
        }
    }

    /// USNO (as above, 69.65° N, 18.96° E): "Object continuously below the Horizon" on 2026-12-08 and 12-09.
    @Test func tromsoNewMoonIsDownAllNight() {
        let moon = Lunar.riseAndSet(in: night(2026, 12, 8, in: "Europe/Oslo"), coordinate: tromso)
        #expect(moon.events.isEmpty)
        #expect(!moon.isUpAtStart)
        #expect(moon.isDownAllNight)
        #expect(moon.illumination == nil)
    }

    /// USNO (as above): "Object continuously above the Horizon" on 2026-12-22 and 12-23.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func tromsoFullMoonIsUpAllNight() throws {
        let moon = Lunar.riseAndSet(in: night(2026, 12, 22, in: "Europe/Oslo"), coordinate: tromso)
        #expect(moon.events.isEmpty)
        #expect(moon.isUpAtStart)
        #expect(moon.isUpAllNight)
        #expect(try #require(moon.illumination) > 0.95)
    }

    // MARK: MoonNight queries

    /// The window's start.
    private let base = Date(timeIntervalSince1970: 1_800_000_000)
    /// - Parameter hours: Hours after `base`.
    /// - Returns: The instant.
    private func at(_ hours: Double) -> Date { base.addingTimeInterval(hours * 3600) }

    /// Up at the start, sets at +3 h, rises at +10 h.
    private var setThenRise: MoonNight {
        MoonNight(isUpAtStart: true,
                  events: [MoonEvent(kind: .set, time: at(3)), MoonEvent(kind: .rise, time: at(10))],
                  illumination: 0.5)
    }

    /// Test: Is up follows the events.
    @Test func isUpFollowsTheEvents() {
        let moon = setThenRise
        #expect(moon.isUp(at: at(1)))
        #expect(!moon.isUp(at: at(5)))
        #expect(moon.isUp(at: at(12)))
    }

    /// Test: Is up during an interval.
    @Test func isUpDuringAnInterval() {
        let moon = setThenRise
        #expect(moon.isUp(during: DateInterval(start: at(2), end: at(4))))
        #expect(!moon.isUp(during: DateInterval(start: at(4), end: at(9))))
        #expect(moon.isUp(during: DateInterval(start: at(4), end: at(11))))
    }

    /// Test: Next event after.
    @Test func nextEventAfter() {
        let moon = setThenRise
        #expect(moon.nextEvent(after: at(0)) == MoonEvent(kind: .set, time: at(3)))
        #expect(moon.nextEvent(after: at(4)) == MoonEvent(kind: .rise, time: at(10)))
        #expect(moon.nextEvent(after: at(11)) == nil)
    }
}
