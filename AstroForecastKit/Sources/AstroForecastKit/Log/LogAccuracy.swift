// AstroForecastKit/Sources/AstroForecastKit/Log/LogAccuracy.swift
//
// Purpose:
//   Forecast accuracy from the observing log: how often each score matched what the observer saw, and
//   whether it runs high or low.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// How the forecast compared with what the observer saw, over the logged nights that have both: the planetary
/// score against the seeing they rated, the deep-sky score against the transparency.
public struct LogAccuracy: Equatable, Sendable {
    /// Which score is compared.
    public enum Kind: Sendable, Equatable {
        /// Planetary against seeing; deep sky against transparency.
        case planetary, deepSky
    }

    /// The mean difference beyond which the forecast is said to run high or low, in rating steps.
    public static let biasThreshold = 0.5

    /// Which score.
    public let kind: Kind
    /// Nights compared.
    public let count: Int
    /// Nights the forecast matched exactly.
    public let exact: Int
    /// Nights the forecast was at most one step off.
    public let withinOne: Int
    /// The mean of forecast minus seen, in rating steps: positive when the forecast promised more.
    public let bias: Double

    /// Creates an accuracy summary.
    /// - Parameters:
    ///   - kind: Which score.
    ///   - count: Nights compared.
    ///   - exact: Nights matched exactly.
    ///   - withinOne: Nights at most one step off.
    ///   - bias: The mean of forecast minus seen.
    public init(kind: Kind, count: Int, exact: Int, withinOne: Int, bias: Double) {
        self.kind = kind
        self.count = count
        self.exact = exact
        self.withinOne = withinOne
        self.bias = bias
    }

    /// The forecast tends to promise more than was seen.
    public var runsHigh: Bool { bias >= Self.biasThreshold }
    /// The forecast tends to promise less than was seen.
    public var runsLow: Bool { bias <= -Self.biasThreshold }

    /// Planetary first, then deep sky; a kind with no comparable nights is left out.
    /// - Parameter entries: The log entries.
    /// - Returns: Up to two summaries.
    public static func compute(_ entries: [LogEntry]) -> [LogAccuracy] {
        [
            accuracy(.planetary, entries.compactMap { e in e.forecastPlanetary.flatMap { f in e.seeing.map { (f, $0) } } }),
            accuracy(.deepSky, entries.compactMap { e in e.forecastDeepSky.flatMap { f in e.transparency.map { (f, $0) } } }),
        ].compactMap { $0 }
    }

    /// Summarizes one kind's comparisons.
    /// - Parameters:
    ///   - kind: Which score.
    ///   - pairs: Each night's forecast and seen ratings.
    /// - Returns: The summary, or nil when there are no pairs.
    private static func accuracy(_ kind: Kind, _ pairs: [(forecast: Rating, seen: Rating)]) -> LogAccuracy? {
        guard !pairs.isEmpty else { return nil }
        let differences = pairs.map { $0.forecast.rawValue - $0.seen.rawValue }
        return LogAccuracy(
            kind: kind, count: pairs.count, exact: differences.filter { $0 == 0 }.count,
            withinOne: differences.filter { abs($0) <= 1 }.count,
            bias: Double(differences.reduce(0, +)) / Double(differences.count))
    }
}
