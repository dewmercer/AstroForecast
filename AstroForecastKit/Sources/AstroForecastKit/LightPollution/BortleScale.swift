// AstroForecastKit/Sources/AstroForecastKit/LightPollution/BortleScale.swift
//
// Purpose:
//   Converts the World Atlas artificial sky brightness (mcd/m²) to a Bortle class 1 to 9, through the sky's total
//   brightness in magnitudes per square arcsecond.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// The conversion from sky brightness to a Bortle class.
public enum BortleScale {
    /// The natural sky background the World Atlas adds artificial brightness to, in mcd/m². Fixed at 0.174.
    static let naturalBackground = 0.174

    /// The luminance in cd/m² of a 0 magnitude per square arcsecond sky. Fixed at 1.08e5.
    static let zeroMagnitudeLuminance = 1.08e5

    /// The darkest sky brightness (magnitudes per square arcsecond) of each class 1 to 8; a sky brighter than the
    /// last edge is class 9. Class 1's edge is 21.97, not the usual 21.99, because the natural sky alone computes
    /// to 21.98 with these constants. The boundaries that matter most to the deep-sky cap are 3|4, 4|5 and 6|7.
    static let bandEdges: [(sqm: Double, bortle: Int)] = [
        (21.97, 1), (21.89, 2), (21.69, 3), (20.49, 4), (19.50, 5), (18.94, 6), (18.38, 7), (17.80, 8),
    ]

    /// The sky brightness for an artificial brightness.
    /// - Parameter artificial: The World Atlas artificial brightness in mcd/m², 0 or more.
    /// - Returns: The total sky brightness in magnitudes per square arcsecond.
    static func skyBrightness(forArtificial artificial: Double) -> Double {
        let total = (artificial + naturalBackground) / 1000
        return -2.5 * log10(total / zeroMagnitudeLuminance)
    }

    /// The Bortle class of a place.
    /// - Parameter value: The artificial sky brightness in mcd/m². Negative or not-a-number counts as no light.
    /// - Returns: The Bortle class, 1 (darkest) to 9 (inner city).
    public static func bortleClass(forBrightness value: Double) -> Int {
        let artificial = value.isNaN ? 0 : max(value, 0)
        let sqm = skyBrightness(forArtificial: artificial)
        return bandEdges.first { sqm >= $0.sqm }?.bortle ?? 9
    }
}
