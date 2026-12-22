// AstroForecastKit/Sources/AstroForecastKit/Seeing/Scoring.swift
//
// Purpose:
//   Hourly scoring: combines cloud, seeing, transparency, haze, darkness and light pollution into the
//   planetary and deep-sky scores, each with the factor that limited it, plus the options that change
//   it.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// What held a score down, shown beside it ("Cloud 60%", "Jet stream 40 m/s").
public enum LimitingFactor: Sendable, Equatable {
    /// Cloud capped the score; the total cloud cover, %.
    case cloud(percent: Int)
    /// Turbulent air (seeing) was the lowest term.
    case seeing
    /// The jet stream was the largest seeing penalty; its speed, rounded.
    case jetStream(metersPerSecond: Int)
    /// Surface gusts were the largest seeing penalty; the gust speed, rounded.
    case gusts(metersPerSecond: Int)
    /// A fast surface temperature drop was the largest seeing penalty.
    case cooling
    /// Poor transparency was the lowest term.
    case transparency
    /// Smoke or heavy haze capped the score; the aerosol optical depth, rounded to 0.1.
    case haze(opticalDepth: Double)
    /// The Sun was too high.
    case twilight
    /// The Moon was up; its illuminated fraction, %.
    case moon(illuminationPercent: Int)
    /// The place's sky glow capped the deep-sky score; its Bortle class.
    case lightPollution(bortle: Int)
    /// The user's observation windows hold no run of their chosen consecutive hours.
    case noObservingWindow
    /// Nothing limited the score (it is Excellent).
    case none
}

/// A rating and what limited it.
public struct Score: Sendable, Equatable {
    /// The rating.
    public var rating: Rating
    /// What held it down; `.none` when Excellent.
    public var limitingFactor: LimitingFactor

    /// Creates a score.
    /// - Parameters:
    ///   - rating: The rating.
    ///   - limitingFactor: What limited it.
    public init(rating: Rating, limitingFactor: LimitingFactor) {
        self.rating = rating
        self.limitingFactor = limitingFactor
    }
}

/// Choices that change how hours are scored.
public struct ScoringOptions: Sendable, Equatable {
    /// Rate deep-sky darkness by the Sun alone, e.g. for narrowband imaging. Planetary is unaffected.
    public var ignoreMoon: Bool
    /// The place's Bortle class, 1 to 9, which caps deep sky (see `Scoring.lightPollutionCap`); nil when unknown.
    public var bortle: Int?
    /// Which hours rate the night: observation windows, twilight and the run length.
    public var night: NightRatingOptions

    /// Creates scoring options; the defaults score as the app does out of the box.
    /// - Parameters:
    ///   - ignoreMoon: Rate deep-sky darkness by the Sun alone.
    ///   - bortle: The place's Bortle class, or nil.
    ///   - night: Which hours rate the night.
    public init(ignoreMoon: Bool = false, bortle: Int? = nil, night: NightRatingOptions = NightRatingOptions()) {
        self.ignoreMoon = ignoreMoon
        self.bortle = bortle
        self.night = night
    }
}

/// Aerosol optical depth (AOD) thresholds for the smoke and haze caps. Below them, aerosols only
/// cost the graded transparency penalty in `TransparencyModel`.
public enum AerosolThresholds {
    /// Deep sky is at most Poor from this AOD.
    public static let deepSkyPoor = 0.5
    /// Deep sky is Bad from this AOD.
    public static let deepSkyBad = 1.0
    /// Planetary is at most Poor from this AOD: thick smoke dims and reddens planets.
    public static let planetaryPoor = 1.0

    /// The AOD rounded to 0.1, as the app shows it. The caps, the grid shading and the limiting
    /// factor all use this value, so a label never disagrees with its cap.
    /// - Parameter aod: The aerosol optical depth.
    /// - Returns: The AOD rounded to one decimal place.
    public static func displayed(_ aod: Double) -> Double {
        (aod * 10).rounded() / 10
    }
}

/// The scoring rules: caps for each condition, and the planetary and deep-sky scores built from them.
public enum Scoring {
    /// The best rating a cloud cover allows: Bad from 80%, Poor from 50%, Fair from 25%, otherwise uncapped.
    /// - Parameter totalCloud: Total cloud cover, %.
    /// - Returns: The cap.
    public static func cloudCap(_ totalCloud: Double) -> Rating {
        if totalCloud >= 80 { return .bad }
        if totalCloud >= 50 { return .poor }
        if totalCloud >= 25 { return .fair }
        return .excellent
    }

    /// The best deep-sky rating a sky of this Bortle class allows: Excellent to 3 (rural), Good at 4
    /// (rural/suburban transition), Fair at 5–6 (suburban), Poor from 7 (suburban/urban transition to inner city).
    /// Unknown leaves the score uncapped.
    /// - Parameter bortle: The Bortle class (1...9), or nil when unknown.
    /// - Returns: The cap.
    public static func lightPollutionCap(_ bortle: Int?) -> Rating {
        guard let bortle else { return .excellent }
        switch bortle {
        case ...3: return .excellent
        case 4: return .good
        case 5...6: return .fair
        default: return .poor
        }
    }

    /// Compares the displayed (rounded) AOD, see `AerosolThresholds.displayed`.
    /// Deep sky is at most Poor from AOD 0.5 and Bad from 1.0.
    /// - Parameter aod: The aerosol optical depth, or nil when unknown (uncapped).
    /// - Returns: The cap.
    public static func deepSkyAerosolCap(_ aod: Double?) -> Rating {
        guard let aod = aod.map(AerosolThresholds.displayed) else { return .excellent }
        if aod >= AerosolThresholds.deepSkyBad { return .bad }
        if aod >= AerosolThresholds.deepSkyPoor { return .poor }
        return .excellent
    }

    /// Compares the displayed (rounded) AOD, see `AerosolThresholds.displayed`.
    /// Planetary is at most Poor from AOD 1.0.
    /// - Parameter aod: The aerosol optical depth, or nil when unknown (uncapped).
    /// - Returns: The cap.
    public static func planetaryAerosolCap(_ aod: Double?) -> Rating {
        guard let aod = aod.map(AerosolThresholds.displayed) else { return .excellent }
        return aod >= AerosolThresholds.planetaryPoor ? .poor : .excellent
    }

    /// Darkness from the Sun (twilight band) and, unless `ignoreMoon`, the Moon: a Moon above the
    /// horizon costs up to four steps by illumination. Ignoring the Moon leaves the twilight band only.
    /// - Parameters:
    ///   - sunAltitude: The Sun's altitude in degrees.
    ///   - moonAltitude: The Moon's altitude in degrees.
    ///   - moonIllumination: The Moon's illuminated fraction, 0...1.
    ///   - ignoreMoon: True to rate by the Sun alone.
    /// - Returns: The darkness rating and its limiting factor (twilight, the Moon, or none).
    public static func darkness(sunAltitude: Double, moonAltitude: Double,
                                moonIllumination: Double, ignoreMoon: Bool = false) -> (Rating, LimitingFactor) {
        let sun: Rating
        if sunAltitude >= -6 { sun = .bad }
        else if sunAltitude >= -12 { sun = .poor }
        else if sunAltitude >= -18 { sun = .fair }
        else { sun = .excellent }
        if !ignoreMoon, moonAltitude > 0 {
            let penalty = Int((moonIllumination * 4).rounded())
            let rating = sun - penalty
            if rating < sun {
                return (rating, .moon(illuminationPercent: Int((moonIllumination * 100).rounded())))
            }
        }
        return (sun, sun < .excellent ? .twilight : .none)
    }

    /// Planets tolerate nautical twilight, but civil twilight caps the score: Bad while the Sun is at
    /// or above −3°, Poor from −6° up to −3°.
    /// Thick smoke (see `AerosolThresholds`) caps the score at Poor; seeing is named on a tie.
    /// - Parameters:
    ///   - cloud: Total cloud cover, %.
    ///   - sunAltitude: The Sun's altitude in degrees.
    ///   - seeing: The hour's seeing estimate.
    ///   - transparency: The hour's transparency; it costs planets one step less than deep sky.
    ///   - aerosolOpticalDepth: The AOD, or nil when unknown.
    /// - Returns: The planetary score: the lowest term and its factor.
    public static func planetary(cloud: Double, sunAltitude: Double, seeing: SeeingEstimate,
                                 transparency: Rating, aerosolOpticalDepth: Double? = nil) -> Score {
        // Listed in tie-break order: the first lowest term wins.
        return lowest([
            (cloudCap(cloud), .cloud(percent: Int(cloud.rounded()))),
            (civilTwilightCap(sunAltitude), .twilight),
            (seeing.rating, seeingFactor(seeing)),
            (planetaryAerosolCap(aerosolOpticalDepth), haze(aerosolOpticalDepth)),
            (transparency + 1, .transparency),
        ])
    }

    /// Smoke and haze cap the score like cloud does (see `AerosolThresholds`). When cloud and haze
    /// cap at the same level, cloud is named, as the more familiar cause. The place's Bortle class caps it
    /// too (`lightPollutionCap`), named after the Moon and twilight, which change from night to night.
    /// - Parameters:
    ///   - cloud: Total cloud cover, %.
    ///   - transparency: The hour's transparency.
    ///   - darkness: The darkness rating and factor (see `darkness(sunAltitude:moonAltitude:moonIllumination:ignoreMoon:)`).
    ///   - aerosolOpticalDepth: The AOD, or nil when unknown.
    ///   - bortle: The place's Bortle class, or nil.
    /// - Returns: The deep-sky score: the lowest term and its factor.
    public static func deepSky(cloud: Double, transparency: Rating,
                               darkness: (Rating, LimitingFactor), aerosolOpticalDepth: Double? = nil,
                               bortle: Int? = nil) -> Score {
        // Listed in tie-break order: the first lowest term wins.
        lowest([
            (cloudCap(cloud), .cloud(percent: Int(cloud.rounded()))),
            (deepSkyAerosolCap(aerosolOpticalDepth), haze(aerosolOpticalDepth)),
            darkness,
            (lightPollutionCap(bortle), .lightPollution(bortle: bortle ?? 0)),
            (transparency, .transparency),
        ])
    }

    /// Names the seeing term with the largest penalty. Shear, and seeing with no penalty term
    /// (e.g. capped for missing upper-air data), read as turbulent air.
    /// - Parameter seeing: The seeing estimate.
    /// - Returns: The limiting factor naming the seeing problem.
    private static func seeingFactor(_ seeing: SeeingEstimate) -> LimitingFactor {
        switch seeing.largestPenalty {
        case .jetStream:
            if let jet = seeing.jetStreamSpeed { return .jetStream(metersPerSecond: Int(jet.rounded())) }
        case .gusts:
            if let gusts = seeing.windGusts { return .gusts(metersPerSecond: Int(gusts.rounded())) }
        case .cooling:
            return .cooling
        case .shear, nil:
            break
        }
        return .seeing
    }

    /// The haze factor, with the AOD rounded to 0.1 for display.
    /// - Parameter aod: The AOD, or nil (shown as 0).
    /// - Returns: The haze factor.
    private static func haze(_ aod: Double?) -> LimitingFactor {
        .haze(opticalDepth: AerosolThresholds.displayed(aod ?? 0))
    }

    /// The planetary twilight cap: Bad from −3°, Poor from −6°, otherwise uncapped.
    /// - Parameter sunAltitude: The Sun's altitude in degrees.
    /// - Returns: The cap.
    private static func civilTwilightCap(_ sunAltitude: Double) -> Rating {
        if sunAltitude >= -3 { return .bad }
        if sunAltitude >= -6 { return .poor }
        return .excellent
    }

    /// The lowest-rated term, the first on a tie; an Excellent result has no limiting factor.
    /// - Parameter terms: The terms in tie-break order (must not be empty).
    /// - Returns: The score.
    private static func lowest(_ terms: [(Rating, LimitingFactor)]) -> Score {
        var best = terms[0]
        for term in terms.dropFirst() where term.0 < best.0 { best = term }
        return Score(rating: best.0, limitingFactor: best.0 == .excellent ? .none : best.1)
    }
}
