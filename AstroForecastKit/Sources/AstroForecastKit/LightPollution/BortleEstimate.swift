// AstroForecastKit/Sources/AstroForecastKit/LightPollution/BortleEstimate.swift
//
// Purpose:
//   Turns a modelled artificial zenith sky brightness (mcd/m², as lightpollutionmap.info serves it) into a sky
//   quality in mag/arcsec² and an estimated Bortle class.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Estimates a place's Bortle class from its modelled sky brightness.
///
/// The Bortle scale is a visual judgement of the whole sky, while the model gives brightness at the zenith only,
/// so the class is an estimate: the user can always choose another.
public enum BortleEstimate {
    /// The natural sky's zenith brightness in mcd/m² (about 22.0 mag/arcsec²), the background the World Atlas
    /// adds artificial brightness to (Falchi et al. 2016).
    public static let naturalBrightness = 0.171168

    /// The sky quality, in mag/arcsec², for an artificial zenith brightness.
    /// - Parameter artificial: The artificial brightness in mcd/m²; a negative value counts as zero.
    /// - Returns: The total sky's brightness in mag/arcsec² (larger is darker), as an SQM would read it.
    public static func skyQuality(artificialBrightness artificial: Double) -> Double {
        let total = (max(artificial, 0) + naturalBrightness) / 1000  // cd/m²
        return -2.5 * log10(total / 108_000)
    }

    /// The lower sky quality limits (mag/arcsec²) of classes 1 to 8; anything brighter than class 8's is class 9.
    /// The bands lightpollutionmap.info uses in its legend.
    static let lowerLimits: [Double] = [21.99, 21.89, 21.69, 20.49, 19.50, 18.94, 18.38, 17.80]

    /// The Bortle class for a sky quality.
    /// - Parameter skyQuality: The sky's brightness in mag/arcsec².
    /// - Returns: The class, 1 (darkest) to 9.
    public static func bortle(skyQuality: Double) -> Int {
        guard skyQuality.isFinite else { return Place.bortleClasses.upperBound }
        for (index, limit) in lowerLimits.enumerated() where skyQuality >= limit {
            return index + 1
        }
        return Place.bortleClasses.upperBound
    }

    /// The Bortle class for an artificial zenith brightness.
    /// - Parameter artificial: The artificial brightness in mcd/m².
    /// - Returns: The class, 1 (darkest) to 9.
    public static func bortle(artificialBrightness artificial: Double) -> Int {
        bortle(skyQuality: skyQuality(artificialBrightness: artificial))
    }
}
