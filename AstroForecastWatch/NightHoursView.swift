// AstroForecastWatch/NightHoursView.swift
//
// Purpose:
//   The watch's hour list for a night: each dark hour's time, cloud cover and both scores' dots.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// A night's dark hours: each hour's time and cloud cover, beside its planetary and deep-sky dots.
struct NightHoursView: View {
    /// The night shown.
    /// The night shown.
    let night: NightForecast
    /// The display settings.
    let display: WatchDisplay
    /// Whether the forecast is stale.
    /// Whether the forecast is stale (dims the dots).
    let isStale: Bool
    /// Tonight's hours are titled "Tonight" or "This Morning"; another night's by its date (the title has no
    /// room for both).
    let label: NightLabel

    /// The view's content.
    var body: some View {
        let timeZone = display.timeZone(for: night.window.timeZone)
        List(night.hours) { hour in
            HStack(alignment: .center, spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: Formatters.time(hour.time, in: timeZone, locale: display.locale))
                        .font(.footnote.monospacedDigit().weight(.semibold))
                    Label {
                        Text(verbatim: Formatters.percent(hour.weather.cloudCover / 100))
                    } icon: {
                        Image(systemName: "cloud")
                    }
                    .labelStyle(.titleAndIcon)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Cloud", comment: "Row: total cloud cover"))
                    .accessibilityValue(Text(verbatim: Formatters.percent(hour.weather.cloudCover / 100)))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    dots(.planetary, hour.planetary.rating)
                    dots(.deepSky, hour.deepSky.rating)
                }
                .opacity(isStale ? 0.4 : 1)
            }
        }
        .navigationTitle(label == .date ? Text(verbatim: Formatters.nightTitle(night.window, label: .date)) : label.heading)
    }

    /// A score's glyph and dots for an hour.
    /// - Parameters:
    ///   - kind: Which score.
    ///   - rating: The hour's rating.
    /// - Returns: The dots.
    private func dots(_ kind: NightScoreKind, _ rating: Rating) -> some View {
        KindDots(kind: kind, rating: rating)
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(rating.label))
    }
}
