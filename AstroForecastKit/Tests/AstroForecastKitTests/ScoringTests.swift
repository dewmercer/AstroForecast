// AstroForecastKit/Tests/AstroForecastKitTests/ScoringTests.swift
//
// Purpose:
//   Tests for the hourly scoring rules: caps, darkness, haze, light pollution and limiting factors.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Testing
import Foundation
@testable import AstroForecastKit

/// A seeing estimate.
/// - Parameters:
///   - rating: The rating.
///   - jet: The jet speed, or nil.
///   - largest: The largest penalty term, or nil.
///   - gusts: The gusts, or nil.
/// - Returns: The estimate.
private func seeing(_ rating: Rating, jet: Double? = nil, largest: SeeingTerm? = nil,
                     gusts: Double? = nil) -> SeeingEstimate {
    SeeingEstimate(rating: rating, arcseconds: 1...2, jetStreamSpeed: jet, maxShear: nil,
                   largestPenalty: largest, windGusts: gusts)
}

/// Full darkness with the Moon down.
private let night = Scoring.darkness(sunAltitude: -30, moonAltitude: -10, moonIllumination: 0.5)

/// Test: Heavy cloud caps both.
@Test func heavyCloudCapsBoth() {
    let p = Scoring.planetary(cloud: 90, sunAltitude: -30, seeing: seeing(.excellent), transparency: .excellent)
    let d = Scoring.deepSky(cloud: 90, transparency: .excellent, darkness: night)
    #expect(p == Score(rating: .bad, limitingFactor: .cloud(percent: 90)))
    #expect(d == Score(rating: .bad, limitingFactor: .cloud(percent: 90)))
}

/// Test: Bright moon limits deep sky.
@Test func brightMoonLimitsDeepSky() {
    let dark = Scoring.darkness(sunAltitude: -30, moonAltitude: 20, moonIllumination: 0.78)
    let d = Scoring.deepSky(cloud: 0, transparency: .excellent, darkness: dark)
    #expect(d == Score(rating: .poor, limitingFactor: .moon(illuminationPercent: 78)))
}

/// Test: Ignored moon leaves twilight only.
@Test func ignoredMoonLeavesTwilightOnly() {
    let dark = Scoring.darkness(sunAltitude: -30, moonAltitude: 20, moonIllumination: 0.78, ignoreMoon: true)
    #expect(dark == (.excellent, .none))
    let twilight = Scoring.darkness(sunAltitude: -15, moonAltitude: 20, moonIllumination: 1, ignoreMoon: true)
    #expect(twilight == (.fair, .twilight))
}

/// Test: Moon below horizon ignored.
@Test func moonBelowHorizonIgnored() {
    let dark = Scoring.darkness(sunAltitude: -30, moonAltitude: -5, moonIllumination: 1)
    let d = Scoring.deepSky(cloud: 0, transparency: .excellent, darkness: dark)
    #expect(d == Score(rating: .excellent, limitingFactor: .none))
}

/// Test: Planetary limited by jet.
@Test func planetaryLimitedByJet() {
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.poor, jet: 50, largest: .jetStream),
                              transparency: .excellent)
    #expect(p == Score(rating: .poor, limitingFactor: .jetStream(metersPerSecond: 50)))
}

/// The seeing reason names the term with the largest penalty, not just any strong jet.
@Test func planetaryNamesLargestSeeingPenalty() {
    /// The planetary limiting factor under fair seeing.
    /// - Parameter largest: The largest seeing penalty, or nil.
    /// - Returns: The factor.
    func factor(_ largest: SeeingTerm?) -> LimitingFactor {
        Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.fair, jet: 36, largest: largest, gusts: 12),
                          transparency: .excellent).limitingFactor
    }
    #expect(factor(.jetStream) == .jetStream(metersPerSecond: 36))
    #expect(factor(.shear) == .seeing)
    #expect(factor(.gusts) == .gusts(metersPerSecond: 12))
    #expect(factor(.cooling) == .cooling)
    #expect(factor(nil) == .seeing)
}

/// A gusty night under a 36 m/s jet: under v2 the gusts cost more than the jet, so they are named.
@Test func gustyNightWithModerateJetNamesGusts() {
    let hour = WeatherHour.fixture(jet: 36, gusts: 12)
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: SeeingModel.estimate(hour, previous: nil),
                              transparency: .excellent)
    #expect(p == Score(rating: .fair, limitingFactor: .gusts(metersPerSecond: 12)))
}

/// Test: Planetary limited by seeing when jet weak.
@Test func planetaryLimitedBySeeingWhenJetWeak() {
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.fair, jet: 20), transparency: .excellent)
    #expect(p == Score(rating: .fair, limitingFactor: .seeing))
}

/// Test: Planetary transparency gets bonus step.
@Test func planetaryTransparencyGetsBonusStep() {
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.excellent), transparency: .fair)
    #expect(p == Score(rating: .good, limitingFactor: .transparency))
}

/// Test: Planetary tie prefers cloud then seeing.
@Test func planetaryTiePrefersCloudThenSeeing() {
    let p = Scoring.planetary(cloud: 60, sunAltitude: -30, seeing: seeing(.poor), transparency: .fair)
    #expect(p.limitingFactor == .cloud(percent: 60))
}

/// Test: Twilight limits deep sky.
@Test func twilightLimitsDeepSky() {
    let dark = Scoring.darkness(sunAltitude: -10, moonAltitude: -5, moonIllumination: 0)
    let d = Scoring.deepSky(cloud: 0, transparency: .excellent, darkness: dark)
    #expect(d == Score(rating: .poor, limitingFactor: .twilight))
}

/// Test: Planetary ignores moon.
@Test func planetaryIgnoresMoon() {
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.excellent), transparency: .excellent)
    #expect(p == Score(rating: .excellent, limitingFactor: .none))
}

/// Test: Planetary capped in civil twilight.
@Test func planetaryCappedInCivilTwilight() {
    /// The planetary score under excellent seeing and transparency.
    /// - Parameters:
    ///   - sun: The Sun's altitude, degrees.
    ///   - cloud: Total cloud, percent (0 to 100); 0 by default.
    /// - Returns: The score.
    func planetary(sun: Double, cloud: Double = 0) -> Score {
        Scoring.planetary(cloud: cloud, sunAltitude: sun, seeing: seeing(.excellent), transparency: .excellent)
    }
    // Bright twilight (Sun at or above −3°): Bad.
    #expect(planetary(sun: -3) == Score(rating: .bad, limitingFactor: .twilight))
    #expect(planetary(sun: 2) == Score(rating: .bad, limitingFactor: .twilight))
    // Later civil twilight (−6° ≤ Sun < −3°): Poor.
    #expect(planetary(sun: -3.1) == Score(rating: .poor, limitingFactor: .twilight))
    #expect(planetary(sun: -6) == Score(rating: .poor, limitingFactor: .twilight))
    // Below civil twilight the cap no longer applies.
    #expect(planetary(sun: -6.1) == Score(rating: .excellent, limitingFactor: .none))
    // Cloud comes first in the tie-break.
    #expect(planetary(sun: -4, cloud: 60) == Score(rating: .poor, limitingFactor: .cloud(percent: 60)))
}

/// Test: Cloud cap thresholds.
@Test func cloudCapThresholds() {
    #expect(Scoring.cloudCap(24.9) == .excellent)
    #expect(Scoring.cloudCap(25) == .fair)
    #expect(Scoring.cloudCap(50) == .poor)
    #expect(Scoring.cloudCap(80) == .bad)
}

// MARK: Smoke and haze (aerosol optical depth)

/// - Returns: A clear, dry, calm hour.
private func clearHour() -> WeatherHour {
    var h = WeatherHour.fixture(jet: 10)
    for level in [PressureLevel.hPa850, .hPa700, .hPa500] { h.levels[level]?.relativeHumidity = 20 }
    h.cloudCoverHigh = 0
    h.visibility = nil
    return h
}

/// Both scores of a clear hour with this AOD.
/// - Parameters:
///   - aod: The aerosol optical depth.
///   - cloud: The cloud cover; 0 by default.
///   - darkness: The darkness; `night` by default.
/// - Returns: The planetary and deep-sky scores.
private func scores(aod: Double, cloud: Double = 0,
                    darkness: (Rating, LimitingFactor) = night) -> (planetary: Score, deepSky: Score) {
    let transparency = TransparencyModel.rating(clearHour(), aerosolOpticalDepth: aod)
    return (
        Scoring.planetary(cloud: cloud, sunAltitude: -30, seeing: seeing(.excellent), transparency: transparency,
                          aerosolOpticalDepth: aod),
        Scoring.deepSky(cloud: cloud, transparency: transparency, darkness: darkness, aerosolOpticalDepth: aod)
    )
}

/// Test: Light haze gets graded penalty only.
@Test func lightHazeGetsGradedPenaltyOnly() {
    let s = scores(aod: 0.3)
    #expect(s.deepSky == Score(rating: .good, limitingFactor: .transparency))
    #expect(s.planetary == Score(rating: .excellent, limitingFactor: .none))
}

/// Test: Moderate smoke caps deep sky at poor.
@Test func moderateSmokeCapsDeepSkyAtPoor() {
    let s = scores(aod: 0.6)
    #expect(s.deepSky == Score(rating: .poor, limitingFactor: .haze(opticalDepth: 0.6)))
    // Below the planetary threshold: only the transparency term applies.
    #expect(s.planetary == Score(rating: .excellent, limitingFactor: .none))
}

/// Test: Thick smoke caps deep sky at bad and planetary at poor.
@Test func thickSmokeCapsDeepSkyAtBadAndPlanetaryAtPoor() {
    let s = scores(aod: 1.5)
    #expect(s.deepSky == Score(rating: .bad, limitingFactor: .haze(opticalDepth: 1.5)))
    #expect(s.planetary == Score(rating: .poor, limitingFactor: .haze(opticalDepth: 1.5)))
}

/// Test: Cloud wins atie with haze.
@Test func cloudWinsATieWithHaze() {
    #expect(scores(aod: 0.6, cloud: 60).deepSky == Score(rating: .poor, limitingFactor: .cloud(percent: 60)))
    #expect(scores(aod: 1.5, cloud: 90).deepSky == Score(rating: .bad, limitingFactor: .cloud(percent: 90)))
    #expect(scores(aod: 1.5, cloud: 60).planetary == Score(rating: .poor, limitingFactor: .cloud(percent: 60)))
}

/// Test: Haze value is rounded to one decimal.
@Test func hazeValueIsRoundedToOneDecimal() {
    #expect(scores(aod: 1.234).deepSky.limitingFactor == .haze(opticalDepth: 1.2))
}

/// Test: Aerosol cap thresholds.
@Test func aerosolCapThresholds() {
    #expect(Scoring.deepSkyAerosolCap(nil) == .excellent)
    #expect(Scoring.deepSkyAerosolCap(0.44) == .excellent)
    #expect(Scoring.deepSkyAerosolCap(AerosolThresholds.deepSkyPoor) == .poor)
    #expect(Scoring.deepSkyAerosolCap(AerosolThresholds.deepSkyBad) == .bad)
    #expect(Scoring.planetaryAerosolCap(nil) == .excellent)
    #expect(Scoring.planetaryAerosolCap(0.94) == .excellent)
    #expect(Scoring.planetaryAerosolCap(AerosolThresholds.planetaryPoor) == .poor)
    #expect(AerosolThresholds.deepSkyPoor == 0.5)
    #expect(AerosolThresholds.deepSkyBad == 1.0)
    #expect(AerosolThresholds.planetaryPoor == 1.0)
}

/// Test: Ignoring the moon keeps the haze cap.
@Test func ignoringTheMoonKeepsTheHazeCap() {
    let ignoring = Scoring.darkness(sunAltitude: -30, moonAltitude: 20, moonIllumination: 0.9, ignoreMoon: true)
    #expect(scores(aod: 1.5, darkness: ignoring).deepSky == Score(rating: .bad, limitingFactor: .haze(opticalDepth: 1.5)))
}

/// Caps use the AOD rounded to 0.1, the value the app shows, so label, shade and cap agree.
@Test func capsUseTheDisplayedAOD() {
    #expect(AerosolThresholds.displayed(0.96) == 1.0)
    #expect(AerosolThresholds.displayed(0.44) == 0.4)
    #expect(Scoring.deepSkyAerosolCap(0.96) == .bad)
    #expect(Scoring.planetaryAerosolCap(0.96) == .poor)
    #expect(Scoring.deepSkyAerosolCap(0.46) == .poor)
    #expect(Scoring.deepSkyAerosolCap(0.44) == .excellent)
    #expect(scores(aod: 0.96).deepSky == Score(rating: .bad, limitingFactor: .haze(opticalDepth: 1.0)))
    #expect(scores(aod: 0.44).deepSky.limitingFactor != .haze(opticalDepth: 0.4))
}

/// On a Poor/Poor tie between seeing and smoke, planetary names the seeing.
@Test func planetarySeeingWinsATieWithHaze() {
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.poor), transparency: .excellent,
                              aerosolOpticalDepth: 1.5)
    #expect(p == Score(rating: .poor, limitingFactor: .seeing))
}

/// No AOD gives the same scores as before the smoke caps.
@Test func missingAODChangesNothing() {
    for cloud in [0.0, 30, 60, 90] {
        for transparency in Rating.allCases {
            for (sun, moon) in [(-30.0, -10.0), (-30, 30), (-10, -10), (-4, -10)] {
                let dark = Scoring.darkness(sunAltitude: sun, moonAltitude: moon, moonIllumination: 0.8)
                #expect(Scoring.deepSky(cloud: cloud, transparency: transparency, darkness: dark, aerosolOpticalDepth: nil)
                    == Scoring.deepSky(cloud: cloud, transparency: transparency, darkness: dark))
                let s = seeing(.fair)
                #expect(Scoring.planetary(cloud: cloud, sunAltitude: sun, seeing: s, transparency: transparency,
                                          aerosolOpticalDepth: nil)
                    == Scoring.planetary(cloud: cloud, sunAltitude: sun, seeing: s, transparency: transparency))
            }
        }
    }
}

// MARK: Light pollution

/// Test: Bortle caps deep sky.
@Test func bortleCapsDeepSky() {
    #expect([1, 2, 3, 4, 5, 6, 7, 8, 9].map(Scoring.lightPollutionCap)
        == [.excellent, .excellent, .excellent, .good, .fair, .fair, .poor, .poor, .poor])
    #expect(Scoring.lightPollutionCap(nil) == .excellent)
}

/// Test: Light pollution limits adark clear sky.
@Test func lightPollutionLimitsADarkClearSky() {
    let d = Scoring.deepSky(cloud: 0, transparency: .excellent, darkness: night, bortle: 7)
    #expect(d == Score(rating: .poor, limitingFactor: .lightPollution(bortle: 7)))
    // Unknown, or a dark site: no cap.
    #expect(Scoring.deepSky(cloud: 0, transparency: .excellent, darkness: night).rating == .excellent)
    #expect(Scoring.deepSky(cloud: 0, transparency: .excellent, darkness: night, bortle: 2).rating == .excellent)
}

/// On a tie the Moon is named before light pollution: it changes from night to night, the sky glow doesn't.
@Test func moonIsNamedBeforeLightPollution() {
    let dark = Scoring.darkness(sunAltitude: -30, moonAltitude: 20, moonIllumination: 0.5)
    #expect(dark.0 == .fair)
    let d = Scoring.deepSky(cloud: 0, transparency: .excellent, darkness: dark, bortle: 5)
    #expect(d == Score(rating: .fair, limitingFactor: .moon(illuminationPercent: 50)))
}

/// Planets shine through city light.
@Test func lightPollutionLeavesPlanetaryAlone() {
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.excellent), transparency: .excellent)
    #expect(p.rating == .excellent)
}
