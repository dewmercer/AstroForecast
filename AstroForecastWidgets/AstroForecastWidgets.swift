// AstroForecastWidgets/AstroForecastWidgets.swift
//
// Purpose:
//   The widget extension's entry point and the Tonight widget's configuration and supported families,
//   with previews.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import SwiftUI
import WidgetKit

/// The widget extension.
@main
struct AstroForecastWidgets: WidgetBundle {
    /// The content.
    var body: some Widget {
        TonightWidget()
    }
}

/// Tonight's two scores at a chosen place: on the Home Screen and the Lock Screen, and on the Mac
/// desktop and in Notification Center (small and medium only).
struct TonightWidget: Widget {
    /// The widget's configuration.
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Tonight", intent: TonightIntent.self, provider: TonightProvider()) { entry in
            TonightWidgetView(entry: entry)
        }
        .configurationDisplayName(Text("Tonight’s Sky", comment: "Widget name in the widget gallery"))
        .description(Text(
            "Tonight’s planetary and deep-sky ratings, and when they are best.",
            comment: "Widget description in the widget gallery"
        ))
        .supportedFamilies(Self.families)
    }

    #if os(iOS)
    /// The families on iOS: Home Screen and Lock Screen.
    static let families: [WidgetFamily] = [
        .systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline,
    ]
    #else
    /// The families on the Mac: desktop and Notification Center.
    static let families: [WidgetFamily] = [.systemSmall, .systemMedium]
    #endif
}

#Preview(as: .systemSmall) {
    TonightWidget()
} timeline: {
    TonightEntry.sample
}

#Preview(as: .systemMedium) {
    TonightWidget()
} timeline: {
    TonightEntry.sample
}

#if os(iOS)
#Preview(as: .accessoryRectangular) {
    TonightWidget()
} timeline: {
    TonightEntry.sample
}
#endif
