import Foundation

public enum LimitingFactor: Sendable, Equatable {
    case cloud(percent: Int)
    case seeing
    case jetStream(metersPerSecond: Int)
    case transparency
    case twilight
    case moon(illuminationPercent: Int)
    case none
}

public struct Score: Sendable, Equatable {
    public var rating: Rating
    public var limitingFactor: LimitingFactor

    public init(rating: Rating, limitingFactor: LimitingFactor) {
        self.rating = rating
        self.limitingFactor = limitingFactor
    }
}

/// Choices that change how hours are scored.
public struct ScoringOptions: Sendable, Equatable {
    /// Rate deep-sky darkness by the Sun alone, e.g. for narrowband imaging. Planetary is unaffected.
    public var ignoreMoon: Bool

    public init(ignoreMoon: Bool = false) {
        self.ignoreMoon = ignoreMoon
    }
}

public enum Scoring {
    public static func cloudCap(_ totalCloud: Double) -> Rating {
        if totalCloud >= 80 { return .bad }
        if totalCloud >= 50 { return .poor }
        if totalCloud >= 25 { return .fair }
        return .excellent
    }

    /// Darkness from the Sun (twilight band) and, unless `ignoreMoon`, the Moon: a Moon above the
    /// horizon costs up to four steps by illumination. Ignoring the Moon leaves the twilight band only.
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
    public static func planetary(cloud: Double, sunAltitude: Double, seeing: SeeingEstimate,
                                 transparency: Rating) -> Score {
        let seeingFactor: LimitingFactor
        if let jet = seeing.jetStreamSpeed, jet >= 35 {
            seeingFactor = .jetStream(metersPerSecond: Int(jet.rounded()))
        } else {
            seeingFactor = .seeing
        }
        // Listed in tie-break order: the first lowest term wins.
        return lowest([
            (cloudCap(cloud), .cloud(percent: Int(cloud.rounded()))),
            (civilTwilightCap(sunAltitude), .twilight),
            (seeing.rating, seeingFactor),
            (transparency + 1, .transparency),
        ])
    }

    public static func deepSky(cloud: Double, transparency: Rating,
                               darkness: (Rating, LimitingFactor)) -> Score {
        lowest([
            (cloudCap(cloud), .cloud(percent: Int(cloud.rounded()))),
            darkness,
            (transparency, .transparency),
        ])
    }

    private static func civilTwilightCap(_ sunAltitude: Double) -> Rating {
        if sunAltitude >= -3 { return .bad }
        if sunAltitude >= -6 { return .poor }
        return .excellent
    }

    private static func lowest(_ terms: [(Rating, LimitingFactor)]) -> Score {
        var best = terms[0]
        for term in terms.dropFirst() where term.0 < best.0 { best = term }
        return Score(rating: best.0, limitingFactor: best.0 == .excellent ? .none : best.1)
    }
}
