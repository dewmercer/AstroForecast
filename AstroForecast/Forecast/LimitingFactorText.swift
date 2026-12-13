// AstroForecast/Forecast/LimitingFactorText.swift
//
// Purpose:
//   The short user-facing text for what limited a score, and the names of the two night scores.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation

/// Which of a night's two scores is shown. (The Kit's `ScoreKind` also has `.either`, for notifications.)
enum NightScoreKind {
    /// The planetary score; the deep-sky score.
    case planetary, deepSky

    /// The score's name.
    var name: LocalizedStringResource {
        switch self {
        case .planetary: LocalizedStringResource("Planetary", comment: "Score for planets, Moon and double stars")
        case .deepSky: LocalizedStringResource("Deep sky", comment: "Score for galaxies, nebulae and clusters")
        }
    }
}

/// The short, user-facing reason behind a score.
enum LimitingFactorText {
    /// - Parameters:
    ///   - factor: The limiting factor.
    ///   - kind: Which score it limited (for the text when nothing did).
    ///   - speedUnit: The unit wind speeds are shown in.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The text, e.g. "Cloud 60%".
    static func text(
        _ factor: LimitingFactor,
        for kind: NightScoreKind,
        speedUnit: UnitSpeed,
        locale: Locale = .current
    ) -> LocalizedStringResource {
        switch factor {
        case .cloud(let percent):
            LocalizedStringResource("Cloud \(percent)%", comment: "Limiting factor: total cloud cover percent")
        case .seeing:
            LocalizedStringResource("Turbulent air", comment: "Limiting factor: poor seeing")
        case .jetStream(let metersPerSecond):
            LocalizedStringResource(
                "Jet stream \(Formatters.speed(Double(metersPerSecond), unit: speedUnit, locale: locale))",
                comment: "Limiting factor: jet stream speed, in the chosen speed unit, e.g. 'Jet stream 198 km/h'"
            )
        case .gusts(let metersPerSecond):
            LocalizedStringResource(
                "Gusts \(Formatters.speed(Double(metersPerSecond), unit: speedUnit, locale: locale))",
                comment: "Limiting factor: surface wind gusts, in the chosen speed unit, e.g. 'Gusts 43 km/h'"
            )
        case .cooling:
            LocalizedStringResource("Rapid cooling", comment: "Limiting factor: the surface air is cooling fast, which unsettles the seeing")
        case .transparency:
            LocalizedStringResource("Poor transparency", comment: "Limiting factor: poor transparency (humidity, thin high cloud or light haze)")
        case .haze(let opticalDepth):
            LocalizedStringResource(
                "Smoke/haze (AOD \(Formatters.aerosolOpticalDepth(opticalDepth, locale: locale)))",
                comment: "Limiting factor: wildfire smoke or heavy haze, with its aerosol optical depth, e.g. 'Smoke/haze (AOD 1.2)'"
            )
        case .twilight:
            LocalizedStringResource("Twilight", comment: "Limiting factor: the sky is not dark enough")
        case .moon(let illuminationPercent):
            LocalizedStringResource("Moon \(illuminationPercent)%", comment: "Limiting factor: moon up, percent illuminated")
        case .lightPollution(let bortle):
            LocalizedStringResource("Light pollution (Bortle \(bortle))", comment: "Limiting factor: the place's sky glow, with its Bortle class 1–9")
        case .noObservingWindow:
            LocalizedStringResource(
                "No observing window",
                comment: "Limiting factor: the user's observation windows hold no run of their chosen consecutive hours"
            )
        case .none:
            switch kind {
            case .planetary:
                LocalizedStringResource("Clear and steady", comment: "Planetary score with no limiting factor")
            case .deepSky:
                LocalizedStringResource("Clear and dark", comment: "Deep-sky score with no limiting factor")
            }
        }
    }
}
