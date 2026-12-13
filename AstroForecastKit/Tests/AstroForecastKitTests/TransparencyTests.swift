// AstroForecastKit/Tests/AstroForecastKitTests/TransparencyTests.swift
//
// Purpose:
//   Tests for the transparency model.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Testing
import Foundation
@testable import AstroForecastKit

/// An hour with this humidity, high cloud and visibility.
/// - Parameters:
///   - rh: Relative humidity, %.
///   - highCloud: High cloud, %; 0 by default.
///   - visibility: Visibility in metres, or nil.
/// - Returns: The hour.
private func hour(rh: Double, highCloud: Double = 0, visibility: Double? = nil) -> WeatherHour {
    var h = WeatherHour.fixture(jet: 10)
    for level in [PressureLevel.hPa850, .hPa700, .hPa500] { h.levels[level]?.relativeHumidity = rh }
    h.cloudCoverHigh = highCloud
    h.visibility = visibility
    return h
}

/// Test: Dry clear is excellent.
@Test func dryClearIsExcellent() {
    #expect(TransparencyModel.rating(hour(rh: 20), aerosolOpticalDepth: 0.05) == .excellent)
}

/// Test: Humid hazy is poor.
@Test func humidHazyIsPoor() {
    #expect(TransparencyModel.rating(hour(rh: 85), aerosolOpticalDepth: 0.4) <= .poor)
}

/// Test: Missing aodignored.
@Test func missingAODIgnored() {
    #expect(TransparencyModel.rating(hour(rh: 20), aerosolOpticalDepth: nil) == .excellent)
}

/// Test: No pressure levels means no humidity penalty.
@Test func noPressureLevelsMeansNoHumidityPenalty() {
    var h = hour(rh: 90)
    h.levels = [:]
    #expect(TransparencyModel.rating(h, aerosolOpticalDepth: nil) == .excellent)
}
