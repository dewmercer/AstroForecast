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
        #if os(iOS)
        WindowGroup {
            mainContent
        }
        .onChange(of: scenePhase, initial: true) { _, phase in scenePhaseChanged(phase) }
        #else
        // One main window, so there is one selected place (and the widget's "Same as app" follows it).
        Window(Text(verbatim: "AstroForecast"), id: MacWindow.main) {
            mainContent
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)
        .onChange(of: scenePhase, initial: true) { _, phase in scenePhaseChanged(phase) }
        .commands { MacCommands(model: model) }

        // ⌘, : the settings, minus the evening alert (iOS only). About has a window of its own.
        Settings {
            SettingsView(model: model)
                .environment(model.settings)
        }

        Window(Text("About AstroForecast", comment: "Mac: title of the About window and its menu item"), id: MacWindow.about) {
            AboutView()
                .frame(width: 460, height: 560)
                .preferredColorScheme(.dark)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        #endif
    }

    private var mainContent: some View {
        ForecastView(model: model)
            .environment(model.settings)
    }

    /// `initial: true` covers launch, since the scene starts out active.
    private func scenePhaseChanged(_ phase: ScenePhase) {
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

#if os(macOS)
/// The Mac's window ids.
enum MacWindow {
    static let main = "main"
    static let about = "about"
}

/// The Mac menu bar: About in the app menu, File > New Place… (⌘N) and View > Refresh (⌘R).
private struct MacCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            AboutCommand()
        }
        CommandGroup(replacing: .newItem) {
            NewPlaceCommand(model: model)
        }
        CommandGroup(before: .toolbar) {
            Button {
                Task { await model.refreshNow() }
            } label: {
                Text("Refresh", comment: "Button: reload the forecast")
            }
            .keyboardShortcut("r")
            Divider()
        }
    }
}

/// App menu > About AstroForecast: opens (or brings forward) the About window.
private struct AboutCommand: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: MacWindow.about)
        } label: {
            Text("About AstroForecast", comment: "Mac: title of the About window and its menu item")
        }
    }
}

/// File > New Place…: brings the main window back if it was closed, then shows the add-place sheet.
private struct NewPlaceCommand: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: MacWindow.main)
            model.requestNewPlace()
        } label: {
            Text("New Place…", comment: "Mac: File menu item that adds a saved place")
        }
        .keyboardShortcut("n")
    }
}
#endif
