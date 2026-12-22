// AstroForecastKit/Sources/AstroForecastKit/Models/Rating.swift
//
// Purpose:
//   The five-step rating (Bad to Excellent) every score in the app uses, with rounding from a
//   continuous value and clamped arithmetic.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// A rating from 1 (bad) to 5 (excellent), ordered so that better ratings compare greater.
public enum Rating: Int, Codable, Comparable, CaseIterable, Sendable {
    /// The ratings, worst to best: bad (1, not worth setting up), poor, fair, good and excellent (5).
    case bad = 1, poor, fair, good, excellent

    /// Rounds half up and clamps to 1...5. Non-finite input yields `.bad`.
    /// - Parameter value: A continuous score, nominally 1...5.
    public init(clamping value: Double) {
        guard value.isFinite else { self = .bad; return }
        let rounded = (value + 0.5).rounded(.down)
        let clamped = min(5, max(1, rounded))
        self = Rating(rawValue: Int(clamped))!
    }

    /// Orders ratings by their raw value.
    /// - Parameters:
    ///   - lhs: The left rating.
    ///   - rhs: The right rating.
    /// - Returns: True when `lhs` is worse than `rhs`.
    public static func < (lhs: Rating, rhs: Rating) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Lowers a rating by `n` steps, stopping at `.bad`.
    /// - Parameters:
    ///   - r: The rating to lower.
    ///   - n: The number of steps.
    /// - Returns: The lowered rating.
    public static func - (r: Rating, n: Int) -> Rating { shifted(r, by: -n) }
    /// Raises a rating by `n` steps, stopping at `.excellent`.
    /// - Parameters:
    ///   - r: The rating to raise.
    ///   - n: The number of steps.
    /// - Returns: The raised rating.
    public static func + (r: Rating, n: Int) -> Rating { shifted(r, by: n) }

    /// Moves a rating by `n` steps (negative lowers it), clamped to 1...5.
    /// - Parameters:
    ///   - r: The rating to move.
    ///   - n: The number of steps.
    /// - Returns: The moved rating.
    private static func shifted(_ r: Rating, by n: Int) -> Rating {
        Rating(rawValue: min(5, max(1, r.rawValue + n)))!
    }
}
