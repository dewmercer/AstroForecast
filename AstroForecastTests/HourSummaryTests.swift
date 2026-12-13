// AstroForecastTests/HourSummaryTests.swift
//
// Purpose:
//   Tests for the VoiceOver one-sentence summary of an hour in the night grid.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// VoiceOver reads each hourly-grid column as one summary.
struct HourSummaryTests {
    /// British English, 24-hour.
    private let gb = Locale(identifier: "en_GB")

    /// - Parameter resource: The localized resource.
    /// - Returns: Its text.
    private func label(_ resource: LocalizedStringResource) -> String { String(localized: resource) }

    /// Test: Summarises an hour.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func summarisesAnHour() throws {
        let night = ForecastBuilder.build(MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon),
                                          coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!,
                                          now: MoonlitLondon.afternoon)[0]
        let zone = night.window.timeZone
        // A dark hour with the nearly full Moon up.
        let hour = try #require(night.hours.first { $0.sunAltitude < -18 && $0.moonAltitude > 0 })
        let time = Formatters.time(hour.time, in: zone, locale: gb)
        let lit = Formatters.percent(hour.moonIllumination, locale: gb)
        #expect(HourSummary.text(hour, timeZone: zone, locale: gb) ==
            "\(time): Planetary \(label(hour.planetary.rating.label)), Deep sky \(label(hour.deepSky.rating.label)), "
            + "Cloud 0%, Seeing \(label(hour.seeing.rating.label)) \(Formatters.arcseconds(hour.seeing.arcseconds, locale: gb)), "
            + "Transparency \(label(hour.transparency.label)), Moon up, \(lit) lit")
        // A twilight hour says so.
        if let twilight = night.hours.first(where: { $0.sunAltitude >= -18 }) {
            #expect(HourSummary.text(twilight, timeZone: zone, locale: gb).hasSuffix("Twilight")
                    || HourSummary.text(twilight, timeZone: zone, locale: gb).contains("Twilight,"))
        }
    }
}
