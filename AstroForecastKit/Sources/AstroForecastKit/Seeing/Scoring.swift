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

public enum Scoring {
    public static func cloudCap(_ totalCloud: Double) -> Rating {
        if totalCloud >= 80 { return .bad }
        if totalCloud >= 50 { return .poor }
        if totalCloud >= 25 { return .fair }
        return .excellent
    }

    public static func darkness(sunAltitude: Double, moonAltitude: Double,
                                moonIllumination: Double) -> (Rating, LimitingFactor) {
        let sun: Rating
        if sunAltitude >= -6 { sun = .bad }
        else if sunAltitude >= -12 { sun = .poor }
        else if sunAltitude >= -18 { sun = .fair }
        else { sun = .excellent }
        if moonAltitude > 0 {
            let penalty = Int((moonIllumination * 4).rounded())
            let rating = sun - penalty
            if rating < sun {
                return (rating, .moon(illuminationPercent: Int((moonIllumination * 100).rounded())))
            }
        }
        return (sun, sun < .excellent ? .twilight : .none)
    }

    /// Planets tolerate twilight, but not a sky brighter than civil twilight (Sun at or above −6°).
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
            (sunAltitude >= -6 ? .poor : .excellent, .twilight),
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

    private static func lowest(_ terms: [(Rating, LimitingFactor)]) -> Score {
        var best = terms[0]
        for term in terms.dropFirst() where term.0 < best.0 { best = term }
        return Score(rating: best.0, limitingFactor: best.0 == .excellent ? .none : best.1)
    }
}
