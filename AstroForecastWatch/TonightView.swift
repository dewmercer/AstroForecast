import AstroForecastKit
import SwiftUI

/// The place and "Tonight", each score's dots, rating, best window and reason, and how fresh the forecast
/// is. Tapping the scores shows tonight's hours. A stale forecast is dimmed and marked "Can’t update".
struct TonightView: View {
    let forecast: WatchForecast
    let display: WatchDisplay

    var body: some View {
        let summary = forecast.summary
        let timeZone = display.timeZone(for: summary.timeZone)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: summary.placeName)
                        .font(.headline)
                        .lineLimit(1)
                    WatchText.tonight
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                NavigationLink(value: summary.night.id) {
                    VStack(alignment: .leading, spacing: 8) {
                        WatchScoreView(kind: .planetary, score: summary.night.planetary, display: display, timeZone: timeZone)
                        WatchScoreView(kind: .deepSky, score: summary.night.deepSky, display: display, timeZone: timeZone)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .opacity(summary.isStale ? 0.4 : 1)
                }
                .buttonStyle(.plain)
                Group {
                    if summary.isStale {
                        WatchText.cantUpdate
                    } else {
                        let time = Formatters.time(summary.fetchedAt, in: timeZone)
                        Text("as of \(time)", comment: "Widget: when the forecast was fetched, e.g. 'as of 16:05'")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A score's name, its dots and rating word, its best window (unless it is Bad all night) and its reason.
private struct WatchScoreView: View {
    let kind: NightScoreKind
    let score: NightScore
    let display: WatchDisplay
    let timeZone: TimeZone

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(kind.name)
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                RatingDots(rating: score.rating)
                Text(score.rating.label)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let window = score.window, score.rating > .bad {
                Label {
                    Text(verbatim: Formatters.compactInterval(window, in: timeZone))
                } icon: {
                    Image(systemName: "clock")
                }
                .font(.caption2)
                .labelStyle(.titleAndIcon)
                .accessibilityLabel(Text(verbatim: Formatters.bestWindow(window, in: timeZone)))
            }
            Text(LimitingFactorText.text(score.limitingFactor, for: kind, speedUnit: display.speedUnit))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }
}
