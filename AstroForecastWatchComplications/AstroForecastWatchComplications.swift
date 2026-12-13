// AstroForecastWatchComplications/AstroForecastWatchComplications.swift
//
// Purpose:
//   The watch complications extension's entry point and the Tonight complication's configuration and
//   families, with previews.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import SwiftUI
import WidgetKit

/// The complications extension.
@main
struct AstroForecastWatchComplications: WidgetBundle {
    /// The content.
    var body: some Widget {
        TonightComplication()
    }
}

/// Tonight's scores on a watch face, at the app's place or a saved one.
struct TonightComplication: Widget {
    /// The widget's configuration.
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Tonight", intent: ComplicationIntent.self, provider: ComplicationProvider()) { entry in
            ComplicationView(entry: entry)
        }
        .configurationDisplayName(Text("Tonight’s Sky", comment: "Widget name in the widget gallery"))
        .description(Text(
            "Tonight’s planetary and deep-sky ratings, and when they are best.",
            comment: "Widget description in the widget gallery"
        ))
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

#Preview(as: .accessoryRectangular) {
    TonightComplication()
} timeline: {
    ComplicationEntry.sample
}

#Preview(as: .accessoryCircular) {
    TonightComplication()
} timeline: {
    ComplicationEntry.sample
}

#Preview(as: .accessoryCorner) {
    TonightComplication()
} timeline: {
    ComplicationEntry.sample
}
