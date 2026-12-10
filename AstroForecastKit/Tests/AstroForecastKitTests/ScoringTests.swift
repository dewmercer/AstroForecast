import Testing
import Foundation
@testable import AstroForecastKit

private func seeing(_ rating: Rating, jet: Double? = nil) -> SeeingEstimate {
    SeeingEstimate(rating: rating, arcseconds: 1...2, jetStreamSpeed: jet, maxShear: nil)
}

private let night = Scoring.darkness(sunAltitude: -30, moonAltitude: -10, moonIllumination: 0.5)

@Test func heavyCloudCapsBoth() {
    let p = Scoring.planetary(cloud: 90, sunAltitude: -30, seeing: seeing(.excellent), transparency: .excellent)
    let d = Scoring.deepSky(cloud: 90, transparency: .excellent, darkness: night)
    #expect(p == Score(rating: .bad, limitingFactor: .cloud(percent: 90)))
    #expect(d == Score(rating: .bad, limitingFactor: .cloud(percent: 90)))
}

@Test func brightMoonLimitsDeepSky() {
    let dark = Scoring.darkness(sunAltitude: -30, moonAltitude: 20, moonIllumination: 0.78)
    let d = Scoring.deepSky(cloud: 0, transparency: .excellent, darkness: dark)
    #expect(d == Score(rating: .poor, limitingFactor: .moon(illuminationPercent: 78)))
}

@Test func ignoredMoonLeavesTwilightOnly() {
    let dark = Scoring.darkness(sunAltitude: -30, moonAltitude: 20, moonIllumination: 0.78, ignoreMoon: true)
    #expect(dark == (.excellent, .none))
    let twilight = Scoring.darkness(sunAltitude: -15, moonAltitude: 20, moonIllumination: 1, ignoreMoon: true)
    #expect(twilight == (.fair, .twilight))
}

@Test func moonBelowHorizonIgnored() {
    let dark = Scoring.darkness(sunAltitude: -30, moonAltitude: -5, moonIllumination: 1)
    let d = Scoring.deepSky(cloud: 0, transparency: .excellent, darkness: dark)
    #expect(d == Score(rating: .excellent, limitingFactor: .none))
}

@Test func planetaryLimitedByJet() {
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.poor, jet: 50), transparency: .excellent)
    #expect(p == Score(rating: .poor, limitingFactor: .jetStream(metersPerSecond: 50)))
}

@Test func planetaryLimitedBySeeingWhenJetWeak() {
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.fair, jet: 20), transparency: .excellent)
    #expect(p == Score(rating: .fair, limitingFactor: .seeing))
}

@Test func planetaryTransparencyGetsBonusStep() {
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.excellent), transparency: .fair)
    #expect(p == Score(rating: .good, limitingFactor: .transparency))
}

@Test func planetaryTiePrefersCloudThenSeeing() {
    let p = Scoring.planetary(cloud: 60, sunAltitude: -30, seeing: seeing(.poor), transparency: .fair)
    #expect(p.limitingFactor == .cloud(percent: 60))
}

@Test func twilightLimitsDeepSky() {
    let dark = Scoring.darkness(sunAltitude: -10, moonAltitude: -5, moonIllumination: 0)
    let d = Scoring.deepSky(cloud: 0, transparency: .excellent, darkness: dark)
    #expect(d == Score(rating: .poor, limitingFactor: .twilight))
}

@Test func planetaryIgnoresMoon() {
    let p = Scoring.planetary(cloud: 0, sunAltitude: -30, seeing: seeing(.excellent), transparency: .excellent)
    #expect(p == Score(rating: .excellent, limitingFactor: .none))
}

@Test func planetaryCappedInCivilTwilight() {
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

@Test func cloudCapThresholds() {
    #expect(Scoring.cloudCap(24.9) == .excellent)
    #expect(Scoring.cloudCap(25) == .fair)
    #expect(Scoring.cloudCap(50) == .poor)
    #expect(Scoring.cloudCap(80) == .bad)
}
