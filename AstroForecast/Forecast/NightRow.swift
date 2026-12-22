// AstroForecast/Forecast/NightRow.swift
//
// Purpose:
//   The pieces of a night in the list: the night row, score lines, the score-name column, and the
//   confidence, time-zone and no-hours captions.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// One of the later nights in the main list: both scores with their reasons.
struct NightRow: View {
    /// The night shown.
    let night: NightForecast

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: Formatters.nightTitle(night.window, isTonight: false))
                    .font(.headline)
                Spacer()
                if night.isLowConfidence {
                    LowConfidenceCaption(modelsDisagree: night.modelsDisagree)
                }
            }
            if night.hours.isEmpty {
                NoHoursCaption()
            } else {
                ScoreLine(kind: .planetary, score: night.planetary, confidence: night.seeingConfidence)
                ScoreLine(kind: .deepSky, score: night.deepSky, confidence: night.confidence)
            }
        }
        .padding(.vertical, 4)
    }
}

/// One score, faded when confidence is low.
/// Compact: "Planetary ●●●●○ Turbulent air". Full adds the rating label and, below, the reason and best window.
struct ScoreLine: View {
    /// One line with a short reason, or the rating, reason and best window.
    enum Style {
        /// One line with a short reason.
        case compact
        /// The rating, reason and best window.
        case full
    }

    /// Which score.
    let kind: NightScoreKind
    /// The score.
    let score: NightScore
    /// Its confidence; low fades the line.
    let confidence: Confidence
    /// The line's style; compact by default.
    var style = Style.compact
    /// The zone the best window is shown in (from `AppSettings.displayTimeZone(for:)`). Unused when compact.
    var timeZone: TimeZone = .current

    /// The display settings.
    @Environment(AppSettings.self) private var settings

    /// The gap between the name, dots and text, in points.
    private let spacing = 10.0

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: spacing) {
                ScoreNameColumn(name: Text(kind.name))
                RatingDots(rating: score.rating)
                switch style {
                case .compact:
                    reason
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                case .full:
                    Text(score.rating.label)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                }
            }
            if style == .full {
                HStack(alignment: .top, spacing: spacing) {
                    // Indents the details under the dots, by the name column's width.
                    ScoreNameColumn(name: Text(kind.name)).hidden()
                    details
                }
            }
        }
        .opacity(confidence == .low ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(score.rating.label))
    }

    /// The reason and best window, under the dots in the full style.
    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            reason
            // An all-Bad night has no window worth suggesting.
            if let window = score.window, score.rating > .bad {
                Text(verbatim: Formatters.bestWindow(window, in: timeZone))
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    /// The limiting factor's text.
    private var reason: Text {
        Text(LimitingFactorText.text(score.limitingFactor, for: kind, speedUnit: settings.resolvedSpeedUnit))
    }
}

/// A score's name, in a column as wide as the widest score name in the current language (at least 84 pt
/// at the default text size), so no name is cut off ("Cielo profundo", "Céu profundo") and the dots and
/// reasons line up between the two score lines. The other names are laid out hidden to size the column.
struct ScoreNameColumn: View {
    /// The score's name.
    let name: Text
    /// Every score name, laid out hidden to size the column.
    var allNames: [Text] = [Text(NightScoreKind.planetary.name), Text(NightScoreKind.deepSky.name)]

    /// The column's least width, scaled with the text size.
    @ScaledMetric(relativeTo: .body) private var minWidth = 84.0

    /// The view's content.
    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(allNames.indices, id: \.self) { index in
                allNames[index].hidden()
            }
            name
        }
        .lineLimit(1)
        .fixedSize()
        .frame(minWidth: minWidth, alignment: .leading)
    }
}

/// "Low confidence" on later nights, or "Models disagree" when the global models' cloud forecasts differ.
struct LowConfidenceCaption: View {
    /// True when the models disagree, rather than the night being far out.
    var modelsDisagree = false

    /// The view's content.
    var body: some View {
        Group {
            if modelsDisagree {
                Text("Models disagree", comment: "Caption on a night whose weather models forecast very different cloud")
            } else {
                Text("Low confidence", comment: "Caption on nights 4–7, whose forecasts are less reliable")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Which zone the times are in: "Times are UTC." in UTC mode, else the place's zone when it
/// differs from the device's. Shows nothing when the times are simply the device's local time.
struct TimeZoneNote: View {
    /// The place's time zone.
    let placeTimeZone: TimeZone
    /// The display settings.
    @Environment(AppSettings.self) private var settings

    /// The view's content.
    var body: some View {
        switch settings.timeDisplay {
        case .utc:
            Text("Times are UTC.", comment: "Shown when the Time display setting is UTC")
        case .local:
            if let zone = Formatters.zoneLabelIfDifferent(placeTimeZone) {
                Text("Times are the place’s local time (\(zone)).", comment: "Shown when the place's time zone differs from the device's")
            }
        }
    }
}

/// "No dark hours left to forecast".
struct NoHoursCaption: View {
    /// The view's content.
    var body: some View {
        Text("No dark hours left to forecast", comment: "A night with no forecast hours")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}

/// Confidence.
extension NightForecast {
    /// Whether either score has low confidence.
    var isLowConfidence: Bool { confidence == .low || seeingConfidence == .low }
}
