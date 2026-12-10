import SwiftUI
import WidgetKit

@main
struct AstroForecastWidgets: WidgetBundle {
    var body: some Widget {
        TonightWidget()
    }
}

/// Tonight's two scores at a chosen place: on the Home Screen and the Lock Screen, and on the Mac
/// desktop and in Notification Center (small and medium only).
struct TonightWidget: Widget {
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
    static let families: [WidgetFamily] = [
        .systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline,
    ]
    #else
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
