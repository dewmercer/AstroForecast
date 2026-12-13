// AstroForecastWatch/WatchSkyView.swift
//
// Purpose:
//   The watch's "What's up" page: a lunar eclipse, the planets well up and the active meteor showers.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// Tonight's "What's up", as on the phone: any lunar eclipse, the planets well up in the dark hours (highest first)
/// and the active meteor showers. A page after the nights.
struct WatchSkyView: View {
    /// The watch's forecast.
    let forecast: WatchForecast
    /// The display settings.
    let display: WatchDisplay

    /// The view's content.
    var body: some View {
        let night = forecast.summary.night
        let timeZone = display.timeZone(for: forecast.summary.timeZone)
        let sky = forecast.sky
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("What's up", comment: "Heading: planets, meteor showers and eclipses on a night")
                    .font(.headline)
                if let eclipse = sky.lunarEclipse {
                    row("moon.fill", SkyText.eclipse(eclipse, timeZone: timeZone, locale: display.locale))
                }
                if sky.planets.isEmpty {
                    Text("No planets well up in the dark hours", comment: "What's up: no planet is at least 10° high while it is dark")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(sky.planets, id: \.planet) { planet in
                    row("circle.circle", SkyText.planet(planet, timeZone: timeZone, locale: display.locale))
                }
                ForEach(sky.showers, id: \.shower) { shower in
                    row("sparkles", SkyText.shower(shower, evening: night.window.eveningDate, locale: display.locale))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// One line with its symbol.
    /// - Parameters:
    ///   - symbol: The SF Symbol's name.
    ///   - text: The line.
    /// - Returns: The row.
    private func row(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbol)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
