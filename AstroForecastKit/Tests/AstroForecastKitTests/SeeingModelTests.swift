// AstroForecastKit/Tests/AstroForecastKitTests/SeeingModelTests.swift
//
// Purpose:
//   Tests for the seeing model's penalties and ratings.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Testing
import Foundation
@testable import AstroForecastKit

/// Test fixtures for the seeing model.
extension WeatherHour {
    /// Levels 1000...500 hPa use `shearProfile` wind speed; 300/250/200 hPa use `jet`.
    /// All winds share one direction. Heights and temperatures follow a standard atmosphere.
    /// - Parameters:
    ///   - jet: The wind at the jet levels, m/s.
    ///   - shearProfile: How fast the wind grows with height below the jet.
    ///   - gusts: The 10 m gusts, m/s.
    ///   - included: The levels present.
    ///   - temperature: The surface temperature, °C.
    /// - Returns: The hour.
    static func fixture(jet: Double, shearProfile: Double = 5, gusts: Double = 2,
                        levels included: Set<PressureLevel> = Set(PressureLevel.allCases),
                        temperature: Double = 15) -> WeatherHour {
        let heights: [PressureLevel: Double] = [
            .hPa1000: 110, .hPa925: 760, .hPa850: 1460, .hPa700: 3010,
            .hPa500: 5570, .hPa300: 9160, .hPa250: 10360, .hPa200: 11790,
        ]
        var levels: [PressureLevel: LevelData] = [:]
        for (level, height) in heights where included.contains(level) {
            let upper = level.rawValue <= 300
            levels[level] = LevelData(
                windSpeed: upper ? jet : shearProfile, windDirection: 270,
                temperature: 15 - 6.5 * height / 1000,
                relativeHumidity: 50, geopotentialHeight: height)
        }
        return WeatherHour(time: Date(timeIntervalSince1970: 0), temperature: temperature,
                           dewPoint: 5, relativeHumidity: 50, windSpeed10m: 2, windGusts10m: gusts,
                           visibility: nil, cloudCover: 0, cloudCoverLow: 0, cloudCoverMid: 0,
                           cloudCoverHigh: 0, levels: levels)
    }
}

/// - Parameter h: An hour.
/// - Returns: Its seeing rating.
private func rating(_ h: WeatherHour) -> Rating { SeeingModel.estimate(h, previous: nil).rating }

/// Test: Calm stable is excellent.
@Test func calmStableIsExcellent() {
    #expect(rating(.fixture(jet: 10, gusts: 2)) == .excellent)
}

/// Pins the v2 jet onset of 25 m/s through the Excellent/Good boundary: the jet penalty passes 0.5
/// at 32.5 m/s. In this fixture the 500 -> 300 hPa shear stays under the 8.5 m/s/km onset up to jet 33.
@Test func jetOnset25PutsExcellentGoodBoundaryAt32_5() {
    #expect(rating(.fixture(jet: 32)) == .excellent)
    #expect(rating(.fixture(jet: 33)) == .good)
}

/// Test: Strong jet is poor or worse.
@Test func strongJetIsPoorOrWorse() {
    #expect(rating(.fixture(jet: 55)) <= .poor)
}

/// Test: Jet monotonic.
@Test func jetMonotonic() {
    var last = Rating.excellent
    for jet in stride(from: 10.0, through: 70, by: 5) {
        let r = rating(.fixture(jet: jet))
        #expect(r <= last)
        last = r
    }
}

/// Test: Shear monotonic.
@Test func shearMonotonic() {
    var last = Rating.excellent
    for diff in stride(from: 0.0, through: 60, by: 5) {
        let r = rating(.fixture(jet: 5 + diff, shearProfile: 5))
        #expect(r <= last)
        last = r
    }
}

/// Test: Gusts monotonic.
@Test func gustsMonotonic() {
    var last = Rating.excellent
    for gusts in stride(from: 0.0, through: 20, by: 1) {
        let r = rating(.fixture(jet: 10, gusts: gusts))
        #expect(r <= last)
        last = r
    }
}

/// Test: Missing upper levels caps at fair.
@Test func missingUpperLevelsCapsAtFair() {
    let h = WeatherHour.fixture(jet: 10, levels: [.hPa1000, .hPa925, .hPa850])
    let e = SeeingModel.estimate(h, previous: nil)
    #expect(e.rating <= .fair)
    #expect(e.jetStreamSpeed == nil)
}

/// Test: Arcseconds match rating.
@Test func arcsecondsMatchRating() {
    // gusts 10 -> penalty 1.0 -> score 4.0 -> .good
    let e = SeeingModel.estimate(.fixture(jet: 10, gusts: 10), previous: nil)
    #expect(e.rating == .good)
    #expect(e.arcseconds == 1.0...1.5)
}

/// Test: Cooling adds penalty.
@Test func coolingAddsPenalty() {
    let now = WeatherHour.fixture(jet: 10, gusts: 7.5, temperature: 10)
    let prev = WeatherHour.fixture(jet: 10, gusts: 7.5, temperature: 13)
    #expect(SeeingModel.estimate(now, previous: nil).rating == .excellent)
    #expect(SeeingModel.estimate(now, previous: prev).rating == .good)
}

/// Test: Stable layer amplifies shear.
@Test func stableLayerAmplifiesShear() {
    var h = WeatherHour.fixture(jet: 10)
    // 850 -> 700 isothermal (lapse < 4 K/km): shear of 3.0 per km is weighted 1.25x.
    h.levels[.hPa850]!.windSpeed = 5
    h.levels[.hPa700]!.windSpeed = 5 + 3 * 1.55
    h.levels[.hPa700]!.temperature = h.levels[.hPa850]!.temperature
    let e = SeeingModel.estimate(h, previous: nil)
    #expect(abs(e.maxShear! - 3.75) < 0.01)
}

/// Shear is a vector difference: equal speeds blowing in opposite directions at adjacent levels
/// shear far more than the same speeds blowing the same way.
/// - Throws: Any error from the code under test or its fixtures, which fails the test.
@Test func opposingWindsShearMoreThanAlignedWinds() throws {
    let aligned = WeatherHour.fixture(jet: 20, shearProfile: 20)
    var opposed = aligned
    opposed.levels[.hPa500]!.windDirection = 90

    let alignedEstimate = SeeingModel.estimate(aligned, previous: nil)
    let opposedEstimate = SeeingModel.estimate(opposed, previous: nil)
    let alignedShear = try #require(alignedEstimate.maxShear)
    let opposedShear = try #require(opposedEstimate.maxShear)
    #expect(alignedShear < 1e-9)
    #expect(opposedShear > 8.5)  // past the point where the shear penalty starts
    #expect(opposedEstimate.rating < alignedEstimate.rating)
}

/// Test: Largest penalty names the term.
@Test func largestPenaltyNamesTheTerm() {
    // jet 36: 0.73; shear 31/3.59 = 8.6 per km: 0.03; gusts 12: 1.0.
    #expect(SeeingModel.estimate(.fixture(jet: 36, gusts: 12), previous: nil).largestPenalty == .gusts)
    #expect(SeeingModel.estimate(.fixture(jet: 36, gusts: 12), previous: nil).windGusts == 12)
    // jet 60: 2.33; shear 55/3.59 = 15.3 per km: capped at 1.5.
    #expect(SeeingModel.estimate(.fixture(jet: 60), previous: nil).largestPenalty == .jetStream)
    // Opposing 20 m/s winds at 500 hPa: shear about 15.6 per km, no jet or gust penalty.
    var opposed = WeatherHour.fixture(jet: 20, shearProfile: 20)
    opposed.levels[.hPa500]!.windDirection = 90
    #expect(SeeingModel.estimate(opposed, previous: nil).largestPenalty == .shear)
    let now = WeatherHour.fixture(jet: 10, temperature: 10)
    let prev = WeatherHour.fixture(jet: 10, temperature: 13)
    #expect(SeeingModel.estimate(now, previous: prev).largestPenalty == .cooling)
    #expect(SeeingModel.estimate(.fixture(jet: 10), previous: nil).largestPenalty == nil)
}
