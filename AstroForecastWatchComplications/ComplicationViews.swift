// AstroForecastWatchComplications/ComplicationViews.swift
//
// Purpose:
//   The complication views for each watch-face family (rectangular, circular, corner, inline) and the
//   set-up and no-forecast messages.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI
import WidgetKit

/// Every complication family: tonight when there is a forecast, otherwise a short message. Tapping it opens
/// the watch app.
struct ComplicationView: View {
    /// The timeline entry shown.
    let entry: ComplicationEntry
    /// The complication's family.
    @Environment(\.widgetFamily) private var family

    /// The view's content.
    var body: some View {
        ComplicationFamilyView(entry: entry, family: family)
            .containerBackground(.clear, for: .widget)
    }
}

/// The view for one family. It takes the family as a value, so it can be drawn outside WidgetKit.
struct ComplicationFamilyView: View {
    /// The timeline entry shown.
    let entry: ComplicationEntry
    /// The complication's family.
    let family: WidgetFamily

    /// The view's content.
    var body: some View {
        switch entry.content {
        case let .summary(summary):
            switch family {
            case .accessoryRectangular: ComplicationRectangularView(entry: entry, summary: summary)
            case .accessoryInline: ComplicationInlineView(summary: summary)
            case .accessoryCorner: ComplicationCornerView(entry: entry, summary: summary)
            default: ComplicationCircularView(entry: entry, summary: summary)
            }
        case .setUp, .chooseAPlace:
            ComplicationMessageView(
                family: family, symbol: ComplicationSymbol.setUp,
                message: Text("Open Astro Forecast on your iPhone", comment: "Apple Watch: no places or settings have arrived from the iPhone yet")
            )
        case .unavailable:
            ComplicationMessageView(family: family, symbol: ComplicationSymbol.noForecast, message: ComplicationText.cantUpdate)
        case .noDarkHours:
            ComplicationMessageView(
                family: family, symbol: ComplicationSymbol.noDarkHours,
                message: Text("No dark hours tonight", comment: "Widget: the forecast loaded, but the sky never gets dark (e.g. the midnight sun)")
            )
        }
    }
}

/// "Tonight" and the better score's best window (or "Can’t update" when stale), then the dots for both
/// scores, as on the iPhone's Lock Screen.
struct ComplicationRectangularView: View {
    /// The timeline entry shown.
    let entry: ComplicationEntry
    /// Tonight's summary.
    let summary: TonightSummary

    /// The view's content.
    var body: some View {
        let better = summary.night.betterScore
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                (summary.isStale ? ComplicationText.cantUpdate : entry.label(for: summary).heading)
                    .font(.headline)
                    .widgetAccentable()
                if !summary.isStale, let window = better.score.window, better.score.rating > .bad {
                    HStack(spacing: 2) {
                        KindGlyph(kind: better.kind)
                        Text(verbatim: Formatters.compactInterval(window, in: entry.displayTimeZone(for: summary), locale: entry.display.locale))
                    }
                    .font(.caption)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            row(.planetary, summary.night.planetary)
            row(.deepSky, summary.night.deepSky)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One score's dots and name.
    /// - Parameters:
    ///   - kind: Which score.
    ///   - score: The score.
    /// - Returns: The row.
    private func row(_ kind: NightScoreKind, _ score: NightScore) -> some View {
        HStack(spacing: 6) {
            KindDots(kind: kind, rating: score.rating)
                .opacity(summary.isStale ? 0.4 : 1)
            Text(kind.name)
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(score.rating.label))
    }
}

/// A 1–5 gauge for the better of the two scores, its glyph saying which.
struct ComplicationCircularView: View {
    /// The timeline entry shown.
    let entry: ComplicationEntry
    /// Tonight's summary.
    let summary: TonightSummary

    /// The view's content.
    var body: some View {
        let better = summary.night.betterScore
        let rating = better.score.rating
        Gauge(value: Double(rating.rawValue), in: 1...5) {
            KindGlyph(kind: better.kind)
        } currentValueLabel: {
            Text(verbatim: "\(rating.rawValue)")
        }
        .gaugeStyle(.accessoryCircular)
        .tint(rating.color)
        .opacity(summary.isStale ? 0.4 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.label(for: summary).heading + Text(verbatim: ", ") + Text(better.kind.name))
        .accessibilityValue(summary.isStale ? ComplicationText.cantUpdate : Text(rating.label))
    }
}

/// The better score's glyph in the corner, with its 1–5 gauge curving along the bezel.
struct ComplicationCornerView: View {
    /// The timeline entry shown.
    let entry: ComplicationEntry
    /// Tonight's summary.
    let summary: TonightSummary

    /// The view's content.
    var body: some View {
        let better = summary.night.betterScore
        let rating = better.score.rating
        KindGlyph(kind: better.kind)
            .font(.title2)
            .widgetAccentable()
            .widgetLabel {
                Gauge(value: Double(rating.rawValue), in: 1...5) {
                    Text(verbatim: "\(rating.rawValue)")
                } currentValueLabel: {
                    Text(verbatim: "\(rating.rawValue)")
                } minimumValueLabel: {
                    Text(verbatim: "1")
                } maximumValueLabel: {
                    Text(verbatim: "5")
                }
                .tint(rating.color)
            }
            .opacity(summary.isStale ? 0.4 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.label(for: summary).heading + Text(verbatim: ", ") + Text(better.kind.name))
            .accessibilityValue(summary.isStale ? ComplicationText.cantUpdate : Text(rating.label))
    }
}

/// Each score's glyph and rating out of 5, planetary first: "◎ 4/5  ✦ 2/5". Numbers rather than rating
/// words, which do not both fit on a watch face in any language ("Excellent / Excellent"); VoiceOver reads
/// the words. Stale: the no-forecast glyph and "Out of date".
struct ComplicationInlineView: View {
    /// Tonight's summary.
    let summary: TonightSummary

    /// The view's content.
    var body: some View {
        if summary.isStale {
            Text(Image(systemName: ComplicationSymbol.noForecast)) + Text(verbatim: " ") + ComplicationText.outOfDate
        } else {
            let night = summary.night
            Self.ratings(planetary: night.planetary.rating, deepSky: night.deepSky.rating)
                .accessibilityLabel(
                    Text(NightScoreKind.planetary.name) + Text(verbatim: " ") + Text(night.planetary.rating.label)
                        + Text(verbatim: ", ") + Text(NightScoreKind.deepSky.name) + Text(verbatim: " ")
                        + Text(night.deepSky.rating.label)
                )
        }
    }

    /// Both scores' glyphs and ratings out of 5.
    /// - Parameters:
    ///   - planetary: The planetary rating.
    ///   - deepSky: The deep-sky rating.
    /// - Returns: The text.
    static func ratings(planetary: Rating, deepSky: Rating) -> Text {
        score(.planetary, planetary) + Text(verbatim: "  ") + score(.deepSky, deepSky)
    }

    /// - Parameters:
    ///   - kind: Which score.
    ///   - rating: Its rating.
    /// - Returns: Its glyph and "n/5".
    private static func score(_ kind: NightScoreKind, _ rating: Rating) -> Text {
        Text(Image(systemName: KindGlyph.symbolName(for: kind))) + Text(verbatim: " \(rating.rawValue)/5")
    }
}

/// The symbols that stand in for a message where there is no room for words.
enum ComplicationSymbol {
    /// No places yet: open the iPhone app.
    static let setUp = "moon.stars"
    /// No forecast, or one too old to trust.
    static let noForecast = "icloud.slash"
    /// The forecast loaded, but it never gets dark.
    static let noDarkHours = "sun.max"
}

/// Set-up and no-forecast messages, fitted to each family.
private struct ComplicationMessageView: View {
    /// The complication's family.
    let family: WidgetFamily
    /// Circular and corner show only this symbol, so each message has its own.
    let symbol: String
    /// The message.
    let message: Text

    /// The view's content.
    var body: some View {
        switch family {
        case .accessoryInline:
            message
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                NightLabel.tonight.heading.font(.headline).widgetAccentable()
                message.font(.caption).lineLimit(2).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            Image(systemName: symbol)
                .font(.title2)
                .widgetAccentable()
                .accessibilityLabel(message)
        }
    }
}

/// Text the complication views share.
private enum ComplicationText {
    /// "Can't update".
    static var cantUpdate: Text {
        Text("Can’t update", comment: "Widget: the forecast could not be fetched and the one shown is old (or there is none)")
    }

    /// "Out of date" (inline, short).
    static var outOfDate: Text {
        Text("Out of date", comment: "Apple Watch inline complication: the forecast could not be updated and the one shown is old (short)")
    }
}
