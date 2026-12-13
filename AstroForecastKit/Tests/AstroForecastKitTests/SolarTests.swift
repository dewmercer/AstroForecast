// AstroForecastKit/Tests/AstroForecastKitTests/SolarTests.swift
//
// Purpose:
//   Tests for the Sun's position and altitude.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Solar.
struct SolarTests {
    /// Test: Julian day epoch.
    @Test func julianDayEpoch() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(year: 2000, month: 1, day: 1, hour: 12))!
        #expect(AstroMath.julianDay(date) == 2451545.0)
    }

    /// Test: Sun meeus25a.
    @Test func sunMeeus25a() {
        let position = Solar.equatorial(julianDay: 2448908.5)
        #expect(abs(position.rightAscension - 198.38083) < 0.01)
        #expect(abs(position.declination - -7.78507) < 0.01)
    }
}
