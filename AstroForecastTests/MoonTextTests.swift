// AstroForecastTests/MoonTextTests.swift
//
// Purpose:
//   Tests for the Moon text: rise, set and illumination during the dark hours.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Tests for Moon Text.
struct MoonTextTests {
    /// British English, 24-hour.
    private let gb = Locale(identifier: "en_GB")
    /// UTC.
    private let utc = TimeZone(identifier: "UTC")!

    /// - Parameters:
    ///   - day: The day of December 2026.
    ///   - hour: The hour (UTC).
    ///   - minute: The minute; 0 by default.
    /// - Returns: The date.
    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// Dark from 18:00 on the 9th to 06:00 on the 10th (UTC).
    private var dark: DateInterval { DateInterval(start: time(9, 18), end: time(10, 6)) }

    /// - Parameters:
    ///   - up: Whether the Moon is up at dusk.
    ///   - events: Its rises and sets.
    ///   - lit: Its illuminated fraction; 0.78 by default.
    /// - Returns: The Moon's night.
    private func moon(up: Bool, _ events: [(MoonEvent.Kind, Date)], lit: Double? = 0.78) -> MoonNight {
        MoonNight(isUpAtStart: up, events: events.map { MoonEvent(kind: $0.0, time: $0.1) }, illumination: lit)
    }

    // MARK: Night detail

    /// Test: Detail lists rise and set.
    @Test func detailListsRiseAndSet() {
        let night = moon(up: false, [(.rise, time(9, 21, 40)), (.set, time(10, 9, 12))])
        #expect(MoonText.detail(night, timeZone: utc, locale: gb) == "Moon 78% · rises 21:40 · sets 09:12")
    }

    /// Test: Detail up all night.
    @Test func detailUpAllNight() {
        #expect(MoonText.detail(moon(up: true, [], lit: 0.12), timeZone: utc, locale: gb) == "Moon 12% · up all night")
    }

    /// Test: Detail down all night.
    @Test func detailDownAllNight() {
        #expect(MoonText.detail(moon(up: false, [], lit: nil), timeZone: utc, locale: gb) == "Moon below horizon all night")
    }

    /// Test: Detail uses the display zone.
    @Test func detailUsesTheDisplayZone() {
        let night = moon(up: true, [(.set, time(9, 23, 30))])
        #expect(MoonText.detail(night, timeZone: TimeZone(identifier: "Asia/Tokyo")!, locale: gb) == "Moon 78% · sets 08:30")
    }

    // MARK: Tonight card

    /// Test: Tonight shows the next event after dusk.
    @Test func tonightShowsTheNextEventAfterDusk() {
        let night = moon(up: true, [(.set, time(10, 1, 12)), (.rise, time(10, 11, 0))])
        #expect(MoonText.tonight(night, dark: dark, timeZone: utc, locale: gb) == "Moon 78% · sets 01:12")
    }

    /// Test: Tonight shows arise during the dark.
    @Test func tonightShowsARiseDuringTheDark() {
        let night = moon(up: false, [(.set, time(9, 14, 0)), (.rise, time(9, 22, 5))], lit: 0.5)
        #expect(MoonText.tonight(night, dark: dark, timeZone: utc, locale: gb) == "Moon 50% · rises 22:05")
    }

    /// Test: Tonight up through the dark.
    @Test func tonightUpThroughTheDark() {
        let night = moon(up: false, [(.rise, time(9, 15, 0))], lit: 0.99)
        #expect(MoonText.tonight(night, dark: dark, timeZone: utc, locale: gb) == "Moon 99% · up all night")
    }

    /// Test: Tonight hidden when the moon is down while dark.
    @Test func tonightHiddenWhenTheMoonIsDownWhileDark() {
        let night = moon(up: true, [(.set, time(9, 16, 0)), (.rise, time(10, 8, 0))])
        #expect(MoonText.tonight(night, dark: dark, timeZone: utc, locale: gb) == nil)
        #expect(MoonText.tonight(moon(up: false, [], lit: nil), dark: dark, timeZone: utc, locale: gb) == nil)
    }

    /// Test: Tonight hidden without darkness.
    @Test func tonightHiddenWithoutDarkness() {
        #expect(MoonText.tonight(moon(up: true, []), dark: nil, timeZone: utc, locale: gb) == nil)
    }
}
