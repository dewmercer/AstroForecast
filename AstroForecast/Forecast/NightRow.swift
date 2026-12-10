import AstroForecastKit
import SwiftUI

/// One of the later nights in the main list: both scores with their reasons.
struct NightRow: View {
    let night: NightForecast

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: Formatters.nightTitle(night.window, isTonight: false))
                    .font(.headline)
                Spacer()
                if night.isLowConfidence {
                    LowConfidenceCaption()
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
    enum Style { case compact, full }

    let kind: NightScoreKind
    let score: NightScore
    let confidence: Confidence
    var style = Style.compact
    /// The zone the best window is shown in (from `AppSettings.displayTimeZone(for:)`). Unused when compact.
    var timeZone: TimeZone = .current

    @Environment(AppSettings.self) private var settings

    private let spacing = 10.0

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
                let interval = Formatters.interval(window, in: timeZone)
                if Formatters.isShortWindow(window) {
                    Text(
                        "Best window \(interval) (1\u{00A0}h only)",
                        comment: "A score's best stretch of hours when it is only about an hour, e.g. 'Best window 07:00–08:00 (1\u{00A0}h only)'"
                    )
                } else {
                    Text(
                        "Best window \(interval)",
                        comment: "A score's best stretch of hours, e.g. 'Best window 01:00–04:00'"
                    )
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    private var reason: Text {
        Text(LimitingFactorText.text(score.limitingFactor, for: kind, speedUnit: settings.resolvedSpeedUnit))
    }
}

/// A score's name, in a column as wide as the widest score name in the current language (at least 84 pt
/// at the default text size), so no name is cut off ("Cielo profundo", "Céu profundo") and the dots and
/// reasons line up between the two score lines. The other names are laid out hidden to size the column.
struct ScoreNameColumn: View {
    let name: Text
    var allNames: [Text] = [Text(NightScoreKind.planetary.name), Text(NightScoreKind.deepSky.name)]

    @ScaledMetric(relativeTo: .body) private var minWidth = 84.0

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

/// Five dots, the first `rating` of them filled.
struct RatingDots: View {
    let rating: Rating

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { index in
                Circle()
                    .fill(index <= rating.rawValue ? rating.color : Color.clear)
                    .strokeBorder(index <= rating.rawValue ? rating.color : Color.secondary, lineWidth: 1.5)
                    .frame(width: 10, height: 10)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("\(rating.rawValue) of 5", comment: "Rating dots, e.g. 4 of 5"))
    }
}

struct LowConfidenceCaption: View {
    var body: some View {
        Text("Low confidence", comment: "Caption on nights 4–7, whose forecasts are less reliable")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

/// Which zone the times are in: "Times are UTC." in UTC mode, else the place's zone when it
/// differs from the device's. Shows nothing when the times are simply the device's local time.
struct TimeZoneNote: View {
    let placeTimeZone: TimeZone
    @Environment(AppSettings.self) private var settings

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

struct NoHoursCaption: View {
    var body: some View {
        Text("No dark hours left to forecast", comment: "A night with no forecast hours")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}

extension NightForecast {
    var isLowConfidence: Bool { confidence == .low || seeingConfidence == .low }
}

extension Rating {
    var label: LocalizedStringResource {
        switch self {
        case .bad: LocalizedStringResource("Bad", comment: "Rating 1 of 5")
        case .poor: LocalizedStringResource("Poor", comment: "Rating 2 of 5")
        case .fair: LocalizedStringResource("Fair", comment: "Rating 3 of 5")
        case .good: LocalizedStringResource("Good", comment: "Rating 4 of 5")
        case .excellent: LocalizedStringResource("Excellent", comment: "Rating 5 of 5")
        }
    }

    /// Bright, distinct hues that stay legible on a black background.
    var color: Color {
        switch self {
        case .bad: Color(red: 1.0, green: 0.35, blue: 0.35)
        case .poor: Color(red: 1.0, green: 0.62, blue: 0.25)
        case .fair: Color(red: 1.0, green: 0.85, blue: 0.3)
        case .good: Color(red: 0.45, green: 0.88, blue: 0.45)
        case .excellent: Color(red: 0.35, green: 0.85, blue: 1.0)
        }
    }
}
