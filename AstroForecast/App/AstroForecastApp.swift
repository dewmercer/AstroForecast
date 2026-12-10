import SwiftUI

@main
struct AstroForecastApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            // Placeholder until the forecast screens land.
            Text(verbatim: "AstroForecast")
        }
        // `initial: true` covers launch, since the scene starts out active.
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            Task { await model.refresh() }
        }
    }
}
