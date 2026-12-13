// AstroForecastKit/Sources/AstroForecastKit/Forecast/BestWindow.swift
//
// Purpose:
//   Finds a night's best observing window from hourly ratings: the best run of good hours, or the best
//   average over a fixed number of consecutive hours.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Window-finding over a chronological series of hourly ratings.
public enum BestWindow {
    /// One hour in seconds: hours this far apart are consecutive.
    private static let hour: TimeInterval = 3600

    /// The best contiguous run of hours: the highest rating reached by a run of at least two
    /// hours, taking the longest such run (earliest on a tie). With no 2-hour run, the best
    /// single hour. A run is only considered down to one step below the best single hour, so
    /// a long stretch of mediocre hours never hides a clearly better single hour
    /// (`[2, 4, 2]` is a 1-hour window rated 4, not a 3-hour window rated 2).
    /// Input must be in chronological order.
    /// - Parameter hours: Each hour's start and rating, earliest first.
    /// - Returns: The window's rating and span, or nil when `hours` is empty.
    public static func find(_ hours: [(time: Date, rating: Rating)]) -> (rating: Rating, interval: DateInterval)? {
        guard !hours.isEmpty else { return nil }
        let peak = hours.reduce(hours[0]) { $1.rating > $0.rating ? $1 : $0 }
        let floor = Rating(rawValue: max(peak.rating.rawValue - 1, Rating.bad.rawValue))!
        for threshold in Rating.allCases.reversed() where threshold >= floor {
            var best: ArraySlice<(time: Date, rating: Rating)>?
            for run in runs(hours, atLeast: threshold) where run.count >= 2 {
                if run.count > (best?.count ?? 0) { best = run }
            }
            if let best { return (threshold, interval(of: best)) }
        }
        return (peak.rating, DateInterval(start: peak.time, duration: hour))
    }

    /// The run of exactly `length` consecutive hours with the highest mean rating (the earliest on a tie),
    /// rated by that mean rounded half up. Hours must be one hour apart to be consecutive. Nil when no run
    /// is that long. Input must be in chronological order.
    public static func bestAverage(
        _ hours: [(time: Date, rating: Rating)], length: Int
    /// - Parameters:
    ///   - hours: Each hour's start and rating, earliest first.
    ///   - length: The run length in hours (1 or more).
    /// - Returns: The best run's rounded mean rating and span, or nil when no run is long enough or `length` < 1.
    ) -> (rating: Rating, interval: DateInterval)? {
        guard length >= 1 else { return nil }
        var best: (total: Int, start: Int)?
        var runStart = 0
        for index in hours.indices {
            if index > 0, hours[index].time.timeIntervalSince(hours[index - 1].time) != hour { runStart = index }
            let start = index - length + 1
            guard start >= runStart else { continue }
            let total = hours[start...index].reduce(0) { $0 + $1.rating.rawValue }
            if total > (best?.total ?? Int.min) { best = (total, start) }
        }
        guard let best else { return nil }
        let run = hours[best.start..<(best.start + length)]
        return (Rating(clamping: Double(best.total) / Double(length)), interval(of: run))
    }

    private static func runs(
        _ hours: [(time: Date, rating: Rating)], atLeast threshold: Rating
    /// Splits the hours into runs of consecutive hours rated at least `threshold`.
    /// - Parameters:
    ///   - hours: Each hour's start and rating, earliest first.
    ///   - threshold: The lowest rating a run may contain.
    /// - Returns: The runs, earliest first.
    ) -> [ArraySlice<(time: Date, rating: Rating)>] {
        var result: [ArraySlice<(time: Date, rating: Rating)>] = []
        var startIndex: Int?
        for index in hours.indices {
            let qualifies = hours[index].rating >= threshold
            let continues = index > 0 && hours[index].time.timeIntervalSince(hours[index - 1].time) == hour
            if qualifies {
                if startIndex == nil || !continues {
                    if let s = startIndex { result.append(hours[s..<index]) }
                    startIndex = index
                }
            } else if let s = startIndex {
                result.append(hours[s..<index])
                startIndex = nil
            }
        }
        if let s = startIndex { result.append(hours[s...]) }
        return result
    }

    /// The span a run covers: from its first hour's start to the end of its last hour.
    /// - Parameter run: A non-empty run of hours.
    /// - Returns: The span.
    private static func interval(of run: ArraySlice<(time: Date, rating: Rating)>) -> DateInterval {
        DateInterval(start: run.first!.time, end: run.last!.time.addingTimeInterval(hour))
    }
}
