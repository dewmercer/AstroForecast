import AstroForecastKit
import SwiftUI

// Rating display shared by the app, the widgets and the Apple Watch app.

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

/// A small symbol for each score where its name does not fit: a ringed planet, or stars.
struct KindGlyph: View {
    let kind: NightScoreKind

    var body: some View {
        Image(systemName: Self.symbolName(for: kind))
            .accessibilityLabel(Text(kind.name))
    }

    /// The SF Symbol: also used inside text, as in the watch's inline complication.
    static func symbolName(for kind: NightScoreKind) -> String {
        kind == .planetary ? "circle.circle" : "sparkles"
    }
}

/// A score's glyph before its dots.
struct KindDots: View {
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

extension NightForecast {
    /// The better of the two scores (deep sky on a tie), where only one fits: the circular widget and the
    /// watch's round complications.
    var betterScore: (kind: NightScoreKind, score: NightScore) {
        deepSky.rating >= planetary.rating ? (.deepSky, deepSky) : (.planetary, planetary)
    }
}
