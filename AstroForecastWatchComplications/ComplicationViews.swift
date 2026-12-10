import AstroForecastKit
import SwiftUI
import WidgetKit

/// Every complication family: tonight when there is a forecast, otherwise a short message. Tapping it opens
/// the watch app.
struct ComplicationView: View {
    let entry: ComplicationEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        ComplicationFamilyView(entry: entry, family: family)
            .containerBackground(.clear, for: .widget)
    }
}

/// The view for one family. It takes the family as a value, so it can be drawn outside WidgetKit.
struct ComplicationFamilyView: View {
    let entry: ComplicationEntry
    let family: WidgetFamily

    var body: some View {
        switch entry.content {
        case let .summary(summary):
            switch family {
            case .accessoryRectangular: ComplicationRectangularView(entry: entry, summary: summary)
            case .accessoryInline: ComplicationInlineView(summary: summary)
            case .accessoryCorner: ComplicationCornerView(summary: summary)
            default: ComplicationCircularView(summary: summary)
            }
        case .setUp, .chooseAPlace:
            ComplicationMessageView(
                family: family,
                message: Text("Open AstroForecast on your iPhone", comment: "Apple Watch: no places or settings have arrived from the iPhone yet")
            )
        case .unavailable:
            ComplicationMessageView(family: family, message: ComplicationText.cantUpdate)
        case .noDarkHours:
            ComplicationMessageView(
                family: family,
                message: Text("No dark hours tonight", comment: "Widget: the forecast loaded, but the sky never gets dark (e.g. the midnight sun)")
            )
        }
    }
}

/// "Tonight" and the better score's best window (or "Can’t update" when stale), then the dots for both
/// scores, as on the iPhone's Lock Screen.
struct ComplicationRectangularView: View {
    let entry: ComplicationEntry
    let summary: TonightSummary

    var body: some View {
        let better = summary.night.betterScore
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                (summary.isStale ? ComplicationText.cantUpdate : ComplicationText.tonight)
                    .font(.headline)
                    .widgetAccentable()
                if !summary.isStale, let window = better.score.window, better.score.rating > .bad {
                    HStack(spacing: 2) {
                        KindGlyph(kind: better.kind)
                        Text(verbatim: Formatters.compactInterval(window, in: entry.displayTimeZone(for: summary)))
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
    let summary: TonightSummary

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
        .accessibilityLabel(ComplicationText.tonight + Text(verbatim: ", ") + Text(better.kind.name))
        .accessibilityValue(summary.isStale ? ComplicationText.cantUpdate : Text(rating.label))
    }
}

/// The better score's glyph in the corner, with its 1–5 gauge curving along the bezel.
struct ComplicationCornerView: View {
    let summary: TonightSummary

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
            .accessibilityLabel(ComplicationText.tonight + Text(verbatim: ", ") + Text(better.kind.name))
            .accessibilityValue(summary.isStale ? ComplicationText.cantUpdate : Text(rating.label))
    }
}

/// "Tonight: Good / Poor": planetary, then deep sky.
struct ComplicationInlineView: View {
    let summary: TonightSummary

    var body: some View {
        if summary.isStale {
            let status = String(localized: "Can’t update", comment: "Widget: the forecast could not be fetched and the one shown is old (or there is none)")
            Text("Tonight: \(status)", comment: "Lock Screen widget: tonight's status when there is no current forecast, e.g. 'Tonight: Can’t update'")
        } else {
            let planetary = String(localized: summary.night.planetary.rating.label)
            let deepSky = String(localized: summary.night.deepSky.rating.label)
            Text("Tonight: \(planetary) / \(deepSky)", comment: "Lock Screen widget: tonight's planetary / deep-sky ratings, e.g. 'Tonight: Good / Poor'")
        }
    }
}

/// Set-up and no-forecast messages, fitted to each family.
private struct ComplicationMessageView: View {
    let family: WidgetFamily
    let message: Text

    var body: some View {
        switch family {
        case .accessoryInline:
            message
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                ComplicationText.tonight.font(.headline).widgetAccentable()
                message.font(.caption).lineLimit(2).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            Image(systemName: "moon.stars")
                .font(.title2)
                .widgetAccentable()
                .accessibilityLabel(message)
        }
    }
}

private enum ComplicationText {
    static var tonight: Text {
        Text("Tonight", comment: "Widget title: tonight's observing conditions")
    }

    static var cantUpdate: Text {
        Text("Can’t update", comment: "Widget: the forecast could not be fetched and the one shown is old (or there is none)")
    }
}
