// AstroForecastKit/Tests/AstroForecastKitTests/NightCalendarTests.swift
//
// Purpose:
//   Tests for night windows, darkness classes and dark hours across latitudes and time zones.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Night Calendar.
struct NightCalendarTests {
    /// London.
    private let london = Coordinate(latitude: 51.51, longitude: -0.13)!
    /// Tromsø, inside the Arctic Circle.
    private let tromso = Coordinate(latitude: 69.65, longitude: 18.96)!
    /// New York.
    private let newYork = Coordinate(latitude: 40.71, longitude: -74.01)!
    /// Paris.
    private let paris = Coordinate(latitude: 48.86, longitude: 2.35)!

    /// - Parameter identifier: A time zone identifier.
    /// - Returns: The time zone.
    private func zone(_ identifier: String) -> TimeZone {
        TimeZone(identifier: identifier)!
    }

    /// An instant from a local date and hour.
    /// - Parameters:
    ///   - year: The year.
    ///   - month: The month.
    ///   - day: The day.
    ///   - hour: The hour.
    ///   - timeZone: The time zone.
    /// - Returns: The instant.
    private func localDate(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int, in timeZone: TimeZone
    ) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// Test: London midsummer has no astronomical night.
    @Test func londonMidsummerHasNoAstronomicalNight() {
        let tz = zone("Europe/London")
        let nights = NightCalendar.nights(
            containing: localDate(2026, 6, 21, 15, in: tz), count: 1, timeZone: tz, coordinate: london
        )
        #expect(nights.count == 1)
        #expect(nights[0].darkness == .nautical)
        #expect(nights[0].darkInterval != nil)
    }

    /// A night is "this morning" from midnight at the place until it ends at noon.
    @Test func morningRunsFromLocalMidnightToNoon() {
        let tz = zone("America/New_York")
        let night = NightCalendar.nights(
            containing: localDate(2026, 12, 29, 20, in: tz), count: 1, timeZone: tz, coordinate: newYork
        )[0]
        let midnight = localDate(2026, 12, 30, 0, in: tz)
        #expect(night.midnight == midnight)
        #expect(!night.isMorning(at: midnight.addingTimeInterval(-1)))
        #expect(night.isMorning(at: midnight))
        #expect(night.isMorning(at: night.end.addingTimeInterval(-1)))
        #expect(!night.isMorning(at: night.end))
    }

    /// Where the clocks go forward at midnight, the morning starts at the day's first moment, 01:00.
    @Test func midnightSkippedByTheClocksIsTheDaysFirstMoment() {
        let tz = zone("America/Santiago")
        let night = NightCalendar.nights(
            containing: localDate(2026, 9, 5, 20, in: tz), count: 1, timeZone: tz,
            coordinate: Coordinate(latitude: -33.45, longitude: -70.67)!
        )[0]
        #expect(night.midnight == localDate(2026, 9, 6, 1, in: tz))
    }

    /// Test: Tromso midnight sun.
    @Test func tromsoMidnightSun() {
        let tz = zone("Europe/Oslo")
        let nights = NightCalendar.nights(
            containing: localDate(2026, 6, 21, 15, in: tz), count: 1, timeZone: tz, coordinate: tromso
        )
        #expect(nights[0].darkness == .none)
        #expect(nights[0].darkHours.isEmpty)
        #expect(nights[0].darkInterval == nil)
    }

    /// Test: Tromso polar night.
    @Test func tromsoPolarNight() {
        let tz = zone("Europe/Oslo")
        let nights = NightCalendar.nights(
            containing: localDate(2026, 12, 21, 15, in: tz), count: 1, timeZone: tz, coordinate: tromso
        )
        #expect(nights[0].darkness == .astronomical)
        #expect(nights[0].darkHours.count == 24)
    }

    /// Test: Dst fall back new york.
    @Test func dstFallBackNewYork() {
        let tz = zone("America/New_York")
        let nights = NightCalendar.nights(
            containing: localDate(2026, 10, 31, 15, in: tz), count: 2, timeZone: tz, coordinate: newYork
        )
        #expect(nights.count == 2)
        #expect(nights[0].end.timeIntervalSince(nights[0].start) == 25 * 3600)
        #expect(nights[1].eveningDate == DateComponents(year: 2026, month: 11, day: 1))
        #expect(nights[1].end.timeIntervalSince(nights[1].start) == 24 * 3600)
        #expect(nights[1].start == localDate(2026, 11, 1, 12, in: tz))
        // The repeated 01:00 hour appears twice, one real hour apart.
        let hours = nights[0].darkHours
        #expect(!hours.isEmpty)
        for (previous, next) in zip(hours, hours.dropFirst()) {
            #expect(next.timeIntervalSince(previous) == 3600)
        }
    }

    /// Test: Dst spring paris.
    @Test func dstSpringParis() {
        let tz = zone("Europe/Paris")
        let nights = NightCalendar.nights(
            containing: localDate(2026, 3, 28, 15, in: tz), count: 1, timeZone: tz, coordinate: paris
        )
        #expect(nights[0].end.timeIntervalSince(nights[0].start) == 23 * 3600)
        #expect(nights[0].eveningDate.day == 28)
    }

    /// Test: After midnight belongs to previous evening.
    @Test func afterMidnightBelongsToPreviousEvening() {
        let tz = zone("Europe/London")
        let nights = NightCalendar.nights(
            containing: localDate(2026, 12, 10, 2, in: tz), count: 1, timeZone: tz, coordinate: london
        )
        #expect(nights[0].eveningDate == DateComponents(year: 2026, month: 12, day: 9))
        #expect(nights[0].start == localDate(2026, 12, 9, 12, in: tz))
    }

    /// Test: Seven nights.
    @Test func sevenNights() {
        let tz = zone("Europe/London")
        let nights = NightCalendar.nights(
            containing: localDate(2026, 12, 10, 15, in: tz), count: 7, timeZone: tz, coordinate: london
        )
        #expect(nights.count == 7)
        for (previous, next) in zip(nights, nights.dropFirst()) {
            #expect(next.start == previous.end)
        }
    }

    /// Test: Dark interval brackets the astronomical threshold.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func darkIntervalBracketsTheAstronomicalThreshold() throws {
        let tz = zone("Europe/London")
        let night = NightCalendar.nights(
            containing: localDate(2026, 12, 10, 15, in: tz), count: 1, timeZone: tz, coordinate: london
        )[0]
        #expect(night.darkness == .astronomical)
        let interval = try #require(night.darkInterval)
        #expect(interval.start > night.start && interval.end < night.end)
        #expect(Solar.altitude(at: interval.start.addingTimeInterval(120), coordinate: london) < -18)
        #expect(Solar.altitude(at: interval.start.addingTimeInterval(-120), coordinate: london) > -18)
        #expect(Solar.altitude(at: interval.end.addingTimeInterval(-120), coordinate: london) < -18)
        #expect(Solar.altitude(at: interval.end.addingTimeInterval(120), coordinate: london) > -18)
    }
}
