import Foundation

/// How the forecast compared with what the observer saw, over the logged nights that have both: the planetary
/// score against the seeing they rated, the deep-sky score against the transparency.
public struct LogAccuracy: Equatable, Sendable {
    public enum Kind: Sendable, Equatable {
        case planetary, deepSky
    }

    /// The mean difference beyond which the forecast is said to run high or low, in rating steps.
    public static let biasThreshold = 0.5

    public let kind: Kind
    /// Nights compared.
    public let count: Int
    /// Nights the forecast matched exactly.
    public let exact: Int
    /// Nights the forecast was at most one step off.
    public let withinOne: Int
    /// The mean of forecast minus seen, in rating steps: positive when the forecast promised more.
    public let bias: Double

    public init(kind: Kind, count: Int, exact: Int, withinOne: Int, bias: Double) {
        self.kind = kind
        self.count = count
        self.exact = exact
        self.withinOne = withinOne
        self.bias = bias
    }

    public var runsHigh: Bool { bias >= Self.biasThreshold }
    public var runsLow: Bool { bias <= -Self.biasThreshold }

    /// Planetary first, then deep sky; a kind with no comparable nights is left out.
    public static func compute(_ entries: [LogEntry]) -> [LogAccuracy] {
        [
            accuracy(.planetary, entries.compactMap { e in e.forecastPlanetary.flatMap { f in e.seeing.map { (f, $0) } } }),
            accuracy(.deepSky, entries.compactMap { e in e.forecastDeepSky.flatMap { f in e.transparency.map { (f, $0) } } }),
        ].compactMap { $0 }
    }

    private static func accuracy(_ kind: Kind, _ pairs: [(forecast: Rating, seen: Rating)]) -> LogAccuracy? {
        guard !pairs.isEmpty else { return nil }
        let differences = pairs.map { $0.forecast.rawValue - $0.seen.rawValue }
        return LogAccuracy(
            kind: kind, count: pairs.count, exact: differences.filter { $0 == 0 }.count,
            withinOne: differences.filter { abs($0) <= 1 }.count,
            bias: Double(differences.reduce(0, +)) / Double(differences.count))
    }
}
