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
        // Fits a 44 mm screen without scrolling; the scroll view is for large text sizes.
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                // Stacked, as the page indicator sits at the top right.
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: summary.placeName)
                        .font(.headline)
                        .lineLimit(1)
                    WatchText.tonight
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                NavigationLink(value: summary.night.id) {
                    VStack(alignment: .leading, spacing: 6) {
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
                        let time = Formatters.time(summary.fetchedAt, in: timeZone, locale: display.locale)
                        Text("as of \(time)", comment: "Widget: when the forecast was fetched, e.g. 'as of 16:05'")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A score's name and rating word over its dots, then its best window (unless it is Bad all night) and
/// its reason on one line.
private struct WatchScoreView: View {
    let kind: NightScoreKind
    let score: NightScore
    let display: WatchDisplay
    let timeZone: TimeZone

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(kind.name)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(score.rating.label)
                    .fontWeight(.semibold)
            }
            .font(.footnote)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            RatingDots(rating: score.rating)
            detail
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }

    /// "⏱ 05–08 · Cloud 59%", or the reason alone.
    private var detail: Text {
        let reason = Text(LimitingFactorText.text(score.limitingFactor, for: kind, speedUnit: display.speedUnit))
        guard let window = score.window, score.rating > .bad else { return reason }
        let interval = Formatters.compactInterval(window, in: timeZone, locale: display.locale)
        return Text(Image(systemName: "clock")).accessibilityLabel(Formatters.bestWindow(window, in: timeZone, locale: display.locale))
            + Text(verbatim: " \(interval) · ").accessibilityLabel(Text(verbatim: ", ")) + reason
    }
}
