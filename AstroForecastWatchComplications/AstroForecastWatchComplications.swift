import SwiftUI
import WidgetKit

@main
struct AstroForecastWatchComplications: WidgetBundle {
    var body: some Widget {
        TonightComplication()
    }
}

/// Tonight's scores on a watch face, at the app's place or a saved one.
struct TonightComplication: Widget {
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
