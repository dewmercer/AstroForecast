import SwiftUI

@main
struct AstroForecastApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        #if os(iOS)
        // Background task handlers must be registered before launch finishes.
        BackgroundRefresh.register(appModel: model)
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ForecastView(model: model)
                .environment(model.settings)
        }
        // `initial: true` covers launch, since the scene starts out active.
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                Task { await model.refresh() }
            #if os(iOS)
            case .background:
                // Cancels the check when notifications are off.
                BackgroundRefresh.scheduleNext(rule: model.settings.notificationRule, now: .now)
            #endif
            default:
                break
            }
        }
    }
}
