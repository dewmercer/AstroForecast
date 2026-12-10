import AstroForecastKit
import SwiftUI
import WidgetKit

/// Every Tonight family: the summary when there is one, otherwise a short message.
struct TonightWidgetView: View {
    let entry: TonightEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(link)
            .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder private var content: some View {
        switch entry.content {
        case let .summary(summary):
            switch family {
            case .systemMedium: TonightMediumView(entry: entry, summary: summary)
            #if os(iOS)
            case .accessoryRectangular: TonightRectangularView(entry: entry, summary: summary)
            case .accessoryCircular: TonightCircularView(entry: entry, summary: summary)
            case .accessoryInline: TonightInlineView(summary: summary)
            #endif
            default: TonightSmallView(entry: entry, summary: summary)
            }
        case .setUp:
            TonightMessageView(
                family: family,
                message: Text("Open AstroForecast to set up", comment: "Widget: the app has not been opened since the update")
            )
        case .chooseAPlace:
            TonightMessageView(
                family: family,
                message: Text("Open AstroForecast to choose a place", comment: "Widget: there are no places to show")
            )
        case .unavailable:
            TonightMessageView(family: family, message: WidgetText.cantUpdate)
        case .noDarkHours:
            TonightMessageView(
                family: family,
                message: Text("No dark hours tonight", comment: "Widget: the forecast loaded, but the sky never gets dark (e.g. the midnight sun)")
            )
        }
    }

    private var link: URL? {
        guard case let .summary(summary) = entry.content else { return nil }
        return NightLink(placeID: summary.placeID, nightStart: summary.night.window.start, timeZone: summary.timeZone).url
    }
}

// MARK: Home Screen

/// The place, "Tonight", a dot row and rating word per score, and how fresh the forecast is.
struct TonightSmallView: View {
    let entry: TonightEntry
    let summary: TonightSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TonightHeading(summary: summary)
            Spacer(minLength: 0)
            WidgetScoreRow(kind: .planetary, score: summary.night.planetary, isStale: summary.isStale)
            WidgetScoreRow(kind: .deepSky, score: summary.night.deepSky, isStale: summary.isStale)
            Spacer(minLength: 0)
            FreshnessText(summary: summary, timeZone: entry.displayTimeZone(for: summary))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// The small widget's content, plus each score's reason and best window and a strip of the next two nights.
struct TonightMediumView: View {
    let entry: TonightEntry
    let summary: TonightSummary

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            TonightSmallView(entry: entry, summary: summary)
                .frame(maxWidth: 150)
            VStack(alignment: .leading, spacing: 4) {
                ScoreDetail(kind: .planetary, score: summary.night.planetary, entry: entry, summary: summary)
                ScoreDetail(kind: .deepSky, score: summary.night.deepSky, entry: entry, summary: summary)
                Spacer(minLength: 0)
                if !summary.nextNights.isEmpty {
                    Divider()
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(summary.nextNights) { night in
                            NextNightCell(night: night, isStale: summary.isStale)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// The place's name over "Tonight".
private struct TonightHeading: View {
    let summary: TonightSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: summary.placeName)
                .font(.headline)
                .lineLimit(1)
            WidgetText.tonight
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// A score's name over its dots and rating word.
private struct WidgetScoreRow: View {
    let kind: NightScoreKind
    let score: NightScore
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(kind.name)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 6) {
                RatingDots(rating: score.rating)
                    .opacity(isStale ? 0.4 : 1)
                Text(score.rating.label)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A score's reason and, unless it is Bad all night, its best window.
private struct ScoreDetail: View {
    let kind: NightScoreKind
    let score: NightScore
    let entry: TonightEntry
    let summary: TonightSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // "Planetary · Cloud 59%": the score's name, then its reason.
            (Text(kind.name).foregroundStyle(.secondary) + Text(verbatim: " · ")
                + Text(LimitingFactorText.text(score.limitingFactor, for: kind, speedUnit: entry.speedUnit)))
                .font(.caption.weight(.medium))
            if let window = score.window, score.rating > .bad {
                Text(verbatim: Formatters.bestWindow(window, in: entry.displayTimeZone(for: summary)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// A later night: its date and both scores' dots.
private struct NextNightCell: View {
    let night: NightForecast
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: Formatters.nightTitle(night.window, isTonight: false))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            KindDots(kind: .planetary, rating: night.planetary.rating)
            KindDots(kind: .deepSky, rating: night.deepSky.rating)
        }
        .opacity(isStale ? 0.4 : 1)
    }
}

/// "as of 16:05", or "Can’t update" once the forecast is stale.
private struct FreshnessText: View {
    let summary: TonightSummary
    let timeZone: TimeZone

    var body: some View {
        Group {
            if summary.isStale {
                WidgetText.cantUpdate
            } else {
                let time = Formatters.time(summary.fetchedAt, in: timeZone)
                Text("as of \(time)", comment: "Widget: when the forecast was fetched, e.g. 'as of 16:05'")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

// MARK: Lock Screen

#if os(iOS)

/// "Tonight" and the best window (or "Can’t update" when stale), then the dots for both scores.
struct TonightRectangularView: View {
    let entry: TonightEntry
    let summary: TonightSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                // Stale: "Can’t update" takes the heading's place, as there is no room beside it in every language.
                (summary.isStale ? WidgetText.cantUpdate : WidgetText.tonight)
                    .font(.headline)
                if !summary.isStale, let window = chosen.score.window, chosen.score.rating > .bad {
                    // The glyph says whose best window it is.
                    HStack(spacing: 2) {
                        KindGlyph(kind: chosen.kind)
                        Text(verbatim: Formatters.compactInterval(window, in: entry.displayTimeZone(for: summary)))
                    }
                    .font(.caption)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            row(.planetary, summary.night.planetary)
            row(.deepSky, summary.night.deepSky)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The score whose best window is shown.
    private var chosen: (kind: NightScoreKind, score: NightScore) { entry.score.pick(from: summary.night) }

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

/// A 1–5 gauge for the chosen score; "Both" shows the better one.
struct TonightCircularView: View {
    let entry: TonightEntry
    let summary: TonightSummary

    var body: some View {
        let chosen = entry.score.pick(from: summary.night)
        let rating = chosen.score.rating
        Gauge(value: Double(rating.rawValue), in: 1...5) {
            KindGlyph(kind: chosen.kind)
        } currentValueLabel: {
            Text(verbatim: "\(rating.rawValue)")
        }
        .gaugeStyle(.accessoryCircular)
        .opacity(summary.isStale ? 0.4 : 1)
        .accessibilityLabel(WidgetText.tonight + Text(verbatim: ", ") + Text(chosen.kind.name))
        .accessibilityValue(summary.isStale ? WidgetText.cantUpdate : Text(rating.label))
    }
}

/// "Tonight: Good / Poor": planetary, then deep sky.
struct TonightInlineView: View {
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
#endif

// MARK: Messages and shared pieces

/// Set-up and no-forecast messages, fitted to each family.
private struct TonightMessageView: View {
    let family: WidgetFamily
    let message: Text

    var body: some View {
        switch family {
        #if os(iOS)
        case .accessoryCircular:
            Image(systemName: "moon.stars")
                .font(.title2)
                .accessibilityLabel(message)
        case .accessoryInline:
            message
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                WidgetText.tonight.font(.headline)
                message.font(.caption).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        #endif
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "moon.stars")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                message
                    .font(.subheadline)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

private enum WidgetText {
    static var tonight: Text {
        Text("Tonight", comment: "Widget title: tonight's observing conditions")
    }

    static var cantUpdate: Text {
        Text("Can’t update", comment: "Widget: the forecast could not be fetched and the one shown is old (or there is none)")
    }
}

extension ScoreChoice {
    /// The score shown when only one fits: the chosen one, or the better of the two for "Both".
    func pick(from night: NightForecast) -> (kind: NightScoreKind, score: NightScore) {
        switch self {
        case .planetary: (.planetary, night.planetary)
        case .deepSky: (.deepSky, night.deepSky)
        case .both:
            night.deepSky.rating >= night.planetary.rating ? (.deepSky, night.deepSky) : (.planetary, night.planetary)
        }
    }
}

/// A small symbol for each score where its name does not fit: a ringed planet, or stars.
private struct KindGlyph: View {
    let kind: NightScoreKind

    var body: some View {
        Image(systemName: kind == .planetary ? "circle.circle" : "sparkles")
            .accessibilityLabel(Text(kind.name))
    }
}

/// A score's glyph before its dots.
private struct KindDots: View {
    let kind: NightScoreKind
    let rating: Rating

    var body: some View {
        HStack(spacing: 3) {
            KindGlyph(kind: kind)
                .font(.system(size: 9))
                .frame(width: 11)
            RatingDots(rating: rating)
        }
    }
}
