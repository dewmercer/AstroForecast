import Foundation

/// A term of the seeing penalty (see docs/seeing-algorithm.md).
public enum SeeingTerm: Sendable, Equatable {
    case jetStream, shear, gusts, cooling
}

public struct SeeingEstimate: Sendable, Equatable {
    public var rating: Rating
    /// Expected seeing disc, arcseconds.
    public var arcseconds: ClosedRange<Double>
    /// Strongest wind over 300/250/200 hPa, m/s.
    public var jetStreamSpeed: Double?
    /// Largest lapse-weighted vector shear between adjacent levels, m/s per km.
    public var maxShear: Double?
    /// The term with the largest penalty; nil when no term costs anything.
    public var largestPenalty: SeeingTerm?
    /// 10 m wind gusts, m/s.
    public var windGusts: Double?

    public init(rating: Rating, arcseconds: ClosedRange<Double>, jetStreamSpeed: Double?, maxShear: Double?,
                largestPenalty: SeeingTerm? = nil, windGusts: Double? = nil) {
        self.rating = rating
        self.arcseconds = arcseconds
        self.jetStreamSpeed = jetStreamSpeed
        self.maxShear = maxShear
        self.largestPenalty = largestPenalty
        self.windGusts = windGusts
    }
}

/// Heuristic seeing model (v2 coefficients). See docs/seeing-algorithm.md.
public enum SeeingModel {
    public static let version = 2

    private static let shearLevels: [PressureLevel] = [.hPa850, .hPa700, .hPa500, .hPa300, .hPa250, .hPa200]
    private static let jetLevels: [PressureLevel] = [.hPa300, .hPa250, .hPa200]

    public static func estimate(_ hour: WeatherHour, previous: WeatherHour?) -> SeeingEstimate {
        let hasUpperAir = hour.levels.keys.contains { $0.rawValue < PressureLevel.hPa850.rawValue }

        var jet: Double?
        var maxShear: Double?
        // In tie-break order: on equal penalties the first term is named.
        var terms: [(SeeingTerm, Double)] = []

        if hasUpperAir {
            jet = jetLevels.compactMap { hour.levels[$0]?.windSpeed }.max()
            maxShear = self.maxShear(hour)
            if let jet { terms.append((.jetStream, clamp((jet - 25) / 15, 0, 2.5))) }
            if let maxShear { terms.append((.shear, clamp((maxShear - 8.5) / 4, 0, 1.5))) }
        }
        terms.append((.gusts, clamp((hour.windGusts10m - 5) / 5, 0, 1.0)))
        if let previous, previous.temperature - hour.temperature > 2 { terms.append((.cooling, 0.5)) }

        let penalty = terms.reduce(0) { $0 + $1.1 }
        var largest: (SeeingTerm, Double)?
        for term in terms where term.1 > (largest?.1 ?? 0) { largest = term }

        var rating = Rating(clamping: 5 - penalty)
        if !hasUpperAir { rating = min(rating, .fair) }
        return SeeingEstimate(rating: rating, arcseconds: arcseconds(for: rating),
                              jetStreamSpeed: jet, maxShear: maxShear,
                              largestPenalty: largest?.0, windGusts: hour.windGusts10m)
    }

    private static func maxShear(_ hour: WeatherHour) -> Double? {
        let present = shearLevels.compactMap { level in hour.levels[level] }
        var best: Double?
        for (lower, upper) in zip(present, present.dropFirst()) {
            let dz = (upper.geopotentialHeight - lower.geopotentialHeight) / 1000
            guard dz > 0 else { continue }
            let (u1, v1) = components(lower)
            let (u2, v2) = components(upper)
            let shear = ((u2 - u1) * (u2 - u1) + (v2 - v1) * (v2 - v1)).squareRoot() / dz
            let lapse = -(upper.temperature - lower.temperature) / dz
            let weighted = shear * (lapse < 4 ? 1.25 : 1.0)
            best = max(best ?? weighted, weighted)
        }
        return best
    }

    /// Meteorological convention: direction is where the wind blows from.
    private static func components(_ level: LevelData) -> (u: Double, v: Double) {
        let rad = level.windDirection * .pi / 180
        return (-level.windSpeed * sin(rad), -level.windSpeed * cos(rad))
    }

    private static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, x))
    }

    private static func arcseconds(for rating: Rating) -> ClosedRange<Double> {
        switch rating {
        case .excellent: 0.5...1.0
        case .good: 1.0...1.5
        case .fair: 1.5...2.5
        case .poor: 2.5...4.0
        case .bad: 4.0...6.0
        }
    }
}
