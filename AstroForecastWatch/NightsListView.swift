// AstroForecastWatch/NightsListView.swift
//
// Purpose:
//   The watch's list of the nights after tonight, with both scores' dots.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// The nights after tonight: each one's date and both scores' dots. Tapping one shows its hours.
struct NightsListView: View {
    /// The watch's forecast.
    let forecast: WatchForecast

    /// The view's content.
    var body: some View {
        List {
            Section {
                ForEach(forecast.nextNights) { night in
                    NavigationLink(value: night.id) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: Formatters.nightTitle(night.window, isTonight: false))
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                            KindDots(kind: .planetary, rating: night.planetary.rating)
                                .accessibilityElement(children: .combine)
                                .accessibilityValue(Text(night.planetary.rating.label))
                            KindDots(kind: .deepSky, rating: night.deepSky.rating)
                                .accessibilityElement(children: .combine)
                                .accessibilityValue(Text(night.deepSky.rating.label))
                        }
                        .opacity(forecast.summary.isStale ? 0.4 : 1)
                    }
                }
            } header: {
                Text("Next nights", comment: "Header above the list of the following nights")
            }
        }
    }
}
