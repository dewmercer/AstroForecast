// AstroForecastKit/Tests/AstroForecastKitTests/DewTests.swift
//
// Purpose:
//   Tests for the dew-risk model.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Testing
import Foundation
@testable import AstroForecastKit

/// A cold, humid hour with this wind.
/// - Parameter wind: Wind speed at 10 m, m/s.
/// - Returns: The hour.
private func hour(wind: Double) -> WeatherHour {
    var h = WeatherHour.fixture(jet: 10, temperature: 10)
    h.dewPoint = 8.5
    h.windSpeed10m = wind
    return h
}

/// Test: Dew risk when spread small and calm.
@Test func dewRiskWhenSpreadSmallAndCalm() { #expect(DewModel.isRisk(hour(wind: 1))) }
/// Test: No dew risk when windy.
@Test func noDewRiskWhenWindy() { #expect(!DewModel.isRisk(hour(wind: 5))) }
