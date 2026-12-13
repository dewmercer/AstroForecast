// AstroForecast/App/AstroForecastApp.swift
//
// Purpose:
//   The app's entry point: builds the app model, its windows and scenes (and the Mac's menus, Settings
//   and About windows), and refreshes when the app becomes active.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import SwiftUI

/// The app.
@main
struct AstroForecastApp: App {
    /// The app's model.
    @State private var model: AppModel
    /// Whether the app is active, inactive or in the background.
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    /// The scene stays active while the app is open, so the Mac also refreshes on these triggers.
    @State private var refreshTrigger: MacRefreshTrigger
    #endif

    /// Creates the model and, on iOS, registers background refresh and starts the watch sync.
    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        #if os(iOS)
        // Background task handlers must be registered before launch finishes.
        BackgroundRefresh.register(appModel: model)
        model.startWatchSync(WatchSync(sender: WCSessionSender()))
        #else
        _refreshTrigger = State(initialValue: MacRefreshTrigger { Task { await model.refresh() } })
        #endif
    }

    /// The app's scenes.
    var body: some Scene {
        #if os(iOS)
        WindowGroup {
            mainContent
        }
        .onChange(of: scenePhase, initial: true) { _, phase in scenePhaseChanged(phase) }
        #else
        // One main window, so there is one selected place (and the widget's "Same as app" follows it).
        Window(Text(verbatim: "Astro Forecast"), id: MacWindow.main) {
            mainContent
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)
        // Widget links (astroforecast://night…) open or bring forward this window, even once it is closed.
        .handlesExternalEvents(matching: ["night"])
        .onChange(of: scenePhase, initial: true) { _, phase in scenePhaseChanged(phase) }
        .commands { MacCommands(model: model) }

        // ⌘, : the settings, minus the evening alert (iOS only). About has a window of its own.
        Settings {
            SettingsView(model: model)
                .environment(model.settings)
        }

        Window(Text("About Astro Forecast", comment: "Mac: title of the About window and its menu item"), id: MacWindow.about) {
            AboutView()
                .frame(width: 460, height: 560)
                .preferredColorScheme(.dark)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        // Never the window for a widget link.
        .handlesExternalEvents(matching: [])
        #endif
    }

    /// The forecast screen with the settings in its environment.
    private var mainContent: some View {
        ForecastView(model: model)
            .environment(model.settings)
    }

    /// `initial: true` covers launch, since the scene starts out active.
    /// Refreshes when active and, on iOS, schedules the evening check on entering the background.
    /// - Parameter phase: The new phase.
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
    /// The main window.
    static let main = "main"
    /// The About window.
    static let about = "about"
}

/// The Mac menu bar: About in the app menu, File > New Place… (⌘N) and View > Refresh (⌘R).
private struct MacCommands: Commands {
    /// The app's model.
    let model: AppModel

    /// The menu commands.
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
    /// Opens a window by id.
    @Environment(\.openWindow) private var openWindow

    /// The view's content.
    var body: some View {
        Button {
            openWindow(id: MacWindow.about)
        } label: {
            Text("About Astro Forecast", comment: "Mac: title of the About window and its menu item")
        }
    }
}

/// File > New Place…: brings the main window back if it was closed, then shows the add-place sheet.
private struct NewPlaceCommand: View {
    /// The app's model.
    let model: AppModel
    /// Opens a window by id.
    @Environment(\.openWindow) private var openWindow

    /// The view's content.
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
