// AstroForecastTests/LimitingFactorTextTests.swift
//
// Purpose:
//   Tests for the text that says what limits a night's score.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Tests for Limiting Factor Text.
struct LimitingFactorTextTests {
    /// - Parameters:
    ///   - factor: The limiting factor.
    ///   - kind: Which score.
    /// - Returns: The reason in English (km/h).
    private func english(_ factor: LimitingFactor, _ kind: NightScoreKind) -> String {
        var resource = LimitingFactorText.text(factor, for: kind, speedUnit: .kilometersPerHour)
        resource.locale = Locale(identifier: "en")
        return String(localized: resource)
    }

    /// Test: Limiting factor moon.
    @Test func limitingFactorMoon() {
        #expect(english(.moon(illuminationPercent: 78), .deepSky) == "Moon 78%")
    }

    /// Jet-stream speed is shown in the chosen speed unit.
    @Test func jetStreamUsesSpeedSetting() {
        var resource = LimitingFactorText.text(
            .jetStream(metersPerSecond: 50), for: .planetary, speedUnit: .knots, locale: Locale(identifier: "en_GB")
        )
        resource.locale = Locale(identifier: "en_GB")
        #expect(String(localized: resource) == "Jet stream 97 kn")
    }

    /// Gust speed is shown in the chosen speed unit.
    @Test func gustsUseSpeedSetting() {
        var resource = LimitingFactorText.text(
            .gusts(metersPerSecond: 12), for: .planetary, speedUnit: .knots, locale: Locale(identifier: "en_GB")
        )
        resource.locale = Locale(identifier: "en_GB")
        #expect(String(localized: resource) == "Gusts 23 kn")
    }

    /// Test: Cooling and shear read as seeing causes.
    @Test func coolingAndShearReadAsSeeingCauses() {
        #expect(english(.cooling, .planetary) == "Rapid cooling")
        #expect(english(.seeing, .planetary) == "Turbulent air")
    }

    /// Kept distinct from "Smoke/haze" and the "Haze (AOD)" row.
    @Test func transparencyReadsPoorTransparency() {
        #expect(english(.transparency, .deepSky) == "Poor transparency")
    }

    /// Test: Smoke shows the aod.
    @Test func smokeShowsTheAOD() {
        #expect(english(.haze(opticalDepth: 1.2), .deepSky) == "Smoke/haze (AOD 1.2)")
        #expect(english(.haze(opticalDepth: 2), .planetary) == "Smoke/haze (AOD 2.0)")
        var resource = LimitingFactorText.text(
            .haze(opticalDepth: 0.6), for: .deepSky, speedUnit: .kilometersPerHour, locale: Locale(identifier: "fr_FR")
        )
        resource.locale = Locale(identifier: "en")
        #expect(String(localized: resource) == "Smoke/haze (AOD 0,6)")
    }

    /// Test: No limiting factor depends on score.
    @Test func noLimitingFactorDependsOnScore() {
        #expect(english(.none, .planetary) == "Clear and steady")
        #expect(english(.none, .deepSky) == "Clear and dark")
    }
}
