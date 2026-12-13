// AstroForecastKit/Sources/AstroForecastKit/Sky/MeteorShowers.swift
//
// Purpose:
//   The major annual meteor showers, their activity dates, peaks, rates and radiants, and which are
//   active on a given night.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// The major annual meteor showers (International Meteor Organization calendar). Dates move by a day or so from
/// year to year; the table's are typical.
public enum MeteorShower: String, CaseIterable, Sendable {
    /// The showers, in calendar order of their peaks.
    case quadrantids, lyrids, etaAquariids, southernDeltaAquariids, perseids, draconids, orionids, leonids, geminids,
         ursids

    /// (month, day) of the first and last active days and of the peak.
    var activity: (start: (Int, Int), peak: (Int, Int), end: (Int, Int)) {
        switch self {
        case .quadrantids: ((12, 28), (1, 3), (1, 12))
        case .lyrids: ((4, 14), (4, 22), (4, 30))
        case .etaAquariids: ((4, 19), (5, 6), (5, 28))
        case .southernDeltaAquariids: ((7, 12), (7, 30), (8, 23))
        case .perseids: ((7, 17), (8, 12), (8, 24))
        case .draconids: ((10, 6), (10, 8), (10, 10))
        case .orionids: ((10, 2), (10, 21), (11, 7))
        case .leonids: ((11, 6), (11, 17), (11, 30))
        case .geminids: ((12, 4), (12, 14), (12, 20))
        case .ursids: ((12, 17), (12, 22), (12, 26))
        }
    }

    /// Meteors an hour at the peak under a perfect sky with the radiant overhead.
    public var zenithalHourlyRate: Int {
        switch self {
        case .quadrantids: 110
        case .lyrids: 18
        case .etaAquariids: 50
        case .southernDeltaAquariids: 25
        case .perseids: 100
        case .draconids: 10
        case .orionids: 20
        case .leonids: 15
        case .geminids: 150
        case .ursids: 10
        }
    }

    /// The radiant's declination in degrees, at the peak.
    public var radiantDeclination: Double {
        switch self {
        case .quadrantids: 49
        case .lyrids: 33
        case .etaAquariids: -1
        case .southernDeltaAquariids: -16
        case .perseids: 58
        case .draconids: 54
        case .orionids: 16
        case .leonids: 21
        case .geminids: 32
        case .ursids: 75
        }
    }
}

/// A shower active on a night, with the date of its peak.
public struct ActiveShower: Sendable, Equatable {
    /// The shower.
    public var shower: MeteorShower
    /// The peak's year, month and day.
    public var peak: DateComponents

    /// Creates an active shower.
    /// - Parameters:
    ///   - shower: The shower.
    ///   - peak: The peak's year, month and day.
    public init(shower: MeteorShower, peak: DateComponents) {
        self.shower = shower
        self.peak = peak
    }
}

/// Looks up the showers active on a night.
public enum MeteorShowers {
    /// The showers active on the night that starts on `evening` (year, month, day), with the date of each one's peak.
    /// - Parameter evening: The night's evening date.
    /// - Returns: The active showers, or none when the date is incomplete.
    public static func active(onEvening evening: DateComponents) -> [ActiveShower] {
        guard let year = evening.year, let month = evening.month, let day = evening.day else { return [] }
        let today = month * 100 + day
        return MeteorShower.allCases.compactMap { shower in
            let (start, peak, end) = shower.activity
            let first = start.0 * 100 + start.1, last = end.0 * 100 + end.1
            let wraps = first > last  // active across New Year
            guard wraps ? (today >= first || today <= last) : (today >= first && today <= last) else { return nil }
            // A shower that wraps peaks in the next year when it is still December.
            let peakValue = peak.0 * 100 + peak.1
            let peakYear = wraps && peakValue < first && today >= first ? year + 1 : year
            return ActiveShower(shower: shower, peak: DateComponents(year: peakYear, month: peak.0, day: peak.1))
        }
    }
}
