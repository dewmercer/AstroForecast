// AstroForecastTests/FormattersTests.swift
//
// Purpose:
//   Tests for the app's formatters: times, intervals, night titles, units and the 12- or 24-hour
//   clock.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Tests for Formatters.
struct FormattersTests {
    /// British English, 24-hour.
    private let gb = Locale(identifier: "en_GB")

    /// 21:00 UTC.
    private let nine = Date(timeIntervalSince1970: 21 * 3600)

    /// Test: Clock overrides the locales hour cycle.
    @Test func clockOverridesTheLocalesHourCycle() {
        let us = Locale(identifier: "en_US")
        #expect(isTwelveHourNine(Formatters.time(nine, in: .gmt, locale: ClockFormat.twelveHour.locale(gb))))
        #expect(Formatters.time(nine, in: .gmt, locale: ClockFormat.twentyFourHour.locale(us)) == "21:00")
        #expect(Formatters.hour(nine, in: .gmt, locale: ClockFormat.twentyFourHour.locale(us)) == "21")
        let window = DateInterval(start: nine, duration: 2 * 3600)
        #expect(!Formatters.compactInterval(window, in: .gmt, locale: ClockFormat.twentyFourHour.locale(us)).contains("PM"))
    }

    /// The current night is "Tonight" with the evening's date until midnight at the place, then "This Morning" with
    /// the morning's; a later night is its date alone.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func nightTitleTurnsToThisMorningAtMidnight() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let coordinate = try #require(Coordinate(latitude: 40.71, longitude: -74.01))
        let evening = Date(timeIntervalSince1970: 1_766_538_000)  // Tue 23 Dec 2025, 20:00 in New York
        let window = try #require(
            NightCalendar.nights(containing: evening, count: 1, timeZone: zone, coordinate: coordinate).first
        )
        let title = { (now: Date) in Formatters.nightTitle(window, label: .current(window, at: now), locale: self.gb) }
        #expect(title(evening) == "Tonight · Tue 23 Dec")
        #expect(title(window.midnight.addingTimeInterval(-1)) == "Tonight · Tue 23 Dec")
        #expect(title(window.midnight) == "This Morning · Wed 24 Dec")
        #expect(Formatters.nightTitle(window, label: .date, locale: gb) == "Tue 23 Dec")
    }

    /// No choice follows the device; a choice changes the locale times are formatted with.
    @Test func displayClockFollowsItsFormat() {
        let clock = DisplayClock(base: gb)
        #expect(clock.locale == gb)
        #expect(Formatters.time(nine, in: .gmt, locale: clock.locale) == "21:00")
        clock.format = .twelveHour
        #expect(isTwelveHourNine(Formatters.time(nine, in: .gmt, locale: clock.locale)))
        clock.format = nil
        #expect(clock.locale == gb)
    }

    /// "09:00 pm", whatever space Foundation puts before the marker (usually U+202F).
    /// - Parameter text: The formatted time.
    /// - Returns: True when it reads 09:00 pm.
    private func isTwelveHourNine(_ text: String) -> Bool {
        text.hasPrefix("09:00") && text.lowercased().hasSuffix("pm")
    }

    /// Test: One hour window is short.
    @Test func oneHourWindowIsShort() {
        #expect(Formatters.isShortWindow(DateInterval(start: Date(timeIntervalSince1970: 0), duration: 3600)))
    }

    /// Test: Two hour window is not short.
    @Test func twoHourWindowIsNotShort() {
        #expect(!Formatters.isShortWindow(DateInterval(start: Date(timeIntervalSince1970: 0), duration: 2 * 3600)))
    }

    /// Test: Window just under two hours is short.
    @Test func windowJustUnderTwoHoursIsShort() {
        #expect(Formatters.isShortWindow(DateInterval(start: Date(timeIntervalSince1970: 0), duration: 2 * 3600 - 1)))
    }

    /// Test: Compact interval is shortest for whole hours.
    @Test func compactIntervalIsShortestForWholeHours() {
        let start = Date(timeIntervalSince1970: 1_798_761_600 + 5 * 3600)
        let window = DateInterval(start: start, duration: 3 * 3600)
        let us = Formatters.compactInterval(window, in: .gmt, locale: Locale(identifier: "en_US"))
        #expect(us.count <= 9)
        #expect(us.contains("5") && us.contains("8") && us.contains("AM"))
        #expect(!us.contains(":"))
        let gb = Formatters.compactInterval(window, in: .gmt, locale: Locale(identifier: "en_GB"))
        #expect(gb.contains("05") && gb.contains("08") && !gb.contains("AM"))
        let fr = Formatters.compactInterval(window, in: .gmt, locale: Locale(identifier: "fr_FR"))
        #expect(fr.contains("05") && fr.contains("08"))
        let off = DateInterval(start: start.addingTimeInterval(1800), duration: 3600)
        #expect(Formatters.compactInterval(off, in: .gmt, locale: Locale(identifier: "en_GB")).contains("05:30"))
    }

    /// Test: Best window flags short windows.
    @Test func bestWindowFlagsShortWindows() {
        let start = Date(timeIntervalSince1970: 3600)
        #expect(Formatters.bestWindow(DateInterval(start: start, duration: 3 * 3600), in: .gmt, locale: gb)
            == "Best window 01:00–04:00")
        #expect(Formatters.bestWindow(DateInterval(start: start, duration: 3600), in: .gmt, locale: gb)
            == "Best window 01:00–02:00 (1\u{00A0}h only)")
    }

    /// Test: Zone label hidden for device zone.
    @Test func zoneLabelHiddenForDeviceZone() {
        let device = TimeZone(identifier: "Europe/London")!
        #expect(Formatters.zoneLabelIfDifferent(device, device: device) == nil)
    }

    /// Test: Zone label shown for other zone.
    @Test func zoneLabelShownForOtherZone() {
        let label = Formatters.zoneLabelIfDifferent(
            TimeZone(identifier: "Asia/Tokyo")!, device: TimeZone(identifier: "Europe/London")!
        )
        #expect(label?.isEmpty == false)
    }

    /// Test: Time uses place zone.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func timeUsesPlaceZone() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let date = try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 21)))
        #expect(Formatters.time(date, in: TimeZone(identifier: "Asia/Tokyo")!, locale: gb) == "06:00")
    }

    /// Test: Unit labels use abbreviated symbols.
    @Test func unitLabelsUseAbbreviatedSymbols() {
        #expect(Formatters.unitName(UnitSpeed.milesPerHour) == "mph")
        #expect(Formatters.unitName(UnitSpeed.kilometersPerHour) == "km/h")
        #expect(Formatters.unitName(UnitSpeed.metersPerSecond) == "m/s")
        #expect(Formatters.unitName(UnitSpeed.knots) == "kn")
        #expect(Formatters.unitName(UnitTemperature.celsius) == "°C")
    }

    /// The jet stream follows the speed setting like surface wind: 50 m/s is about 97 knots.
    @Test func jetStreamFollowsSpeedSetting() {
        #expect(Formatters.speedValue(50, unit: .knots, locale: gb) == "97")
        #expect(Formatters.speed(50, unit: .knots, locale: gb) == "97 kn")
    }

    /// Test: Coordinate decimal.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func coordinateDecimal() throws {
        let coordinate = try #require(Coordinate(latitude: 51.5074, longitude: -0.1278))
        #expect(Formatters.coordinate(coordinate, format: .decimal, locale: gb) == "51.51°, -0.13°")
    }

    /// Test: Coordinate degrees minutes seconds.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func coordinateDegreesMinutesSeconds() throws {
        let coordinate = try #require(Coordinate(latitude: 51.5074, longitude: -0.1278))
        #expect(Formatters.coordinate(coordinate, format: .degreesMinutesSeconds, locale: gb) == "51°30′27″N, 0°07′40″W")
    }

    /// Seconds that round up to 60 carry into the minutes.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func coordinateDegreesMinutesSecondsCarries() throws {
        let coordinate = try #require(Coordinate(latitude: -33.99999, longitude: 151.0))
        #expect(Formatters.coordinate(coordinate, format: .degreesMinutesSeconds, locale: gb) == "34°00′00″S, 151°00′00″E")
    }

    /// Test: Speed conversion.
    @Test func speedConversion() {
        #expect(Formatters.speed(10, unit: .kilometersPerHour, locale: gb) == "36 km/h")
    }
}
