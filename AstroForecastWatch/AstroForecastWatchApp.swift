import AstroForecastKit
import SwiftUI
import WidgetKit

@main
struct AstroForecastWatchApp: App {
    @State private var store: WatchStore
    @State private var model: WatchForecastModel
    /// Kept for the app's lifetime: `WCSession` holds its delegate weakly.
    private let receiver: WatchSessionReceiver?

    init() {
        #if DEBUG
        if WatchSample.isRequested {
            let store = WatchStore(fileURL: nil)
            store.apply(WatchSample.snapshot)
            _store = State(initialValue: store)
            _model = State(initialValue: WatchSample.model())
            receiver = nil
            return
        }
        #endif
        let store = WatchStore(fileURL: Self.snapshotURL(), complications: Self.complications)
        _store = State(initialValue: store)
        _model = State(initialValue: WatchForecastModel.live(complications: Self.complications))
        receiver = WatchSessionReceiver(store: store)
    }

    var body: some Scene {
        let receiver = receiver
        WindowGroup {
            WatchRootView(store: store, model: model)
        }
        // Woken for iPhone data while not running: stay up until the new snapshot is applied, saved
        // and the complications reloaded, so the watch face follows the phone.
        .backgroundTask(.watchConnectivity) {
            await receiver?.finishDeliveries()
        }
    }

    /// The complications read the same snapshot and forecast cache: reload them when either changes, and
    /// re-read their place choices when the snapshot does.
    private static let complications = ComplicationReloader(
        reloadTimelines: { WidgetCenter.shared.reloadAllTimelines() },
        invalidateRecommendations: { WidgetCenter.shared.invalidateConfigurationRecommendations() }
    )

    /// In the App Group, so the complications can read it; without the group (an unsigned build), the app's own.
    private static func snapshotURL() -> URL? {
        if let container = WatchGroup.containerURL() { return WatchGroup.snapshotURL(in: container) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(WatchGroup.snapshotFileName)
    }
}

/// Tonight, then (scrolling down) the next nights; tapping a night shows its hours. Refreshes on launch,
/// when the iPhone sends new places or settings, and whenever the app becomes active.
struct WatchRootView: View {
    let store: WatchStore
    let model: WatchForecastModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let display = WatchDisplay(snapshot: store.snapshot)
        NavigationStack {
            switch model.content {
            case let .forecast(forecast):
                TabView {
                    TonightView(forecast: forecast, display: display)
                    if !forecast.nextNights.isEmpty {
                        NightsListView(forecast: forecast)
                    }
                    WatchSkyView(forecast: forecast, display: display)
                }
                .tabViewStyle(.verticalPage)
                .navigationDestination(for: NightForecast.ID.self) { id in
                    if let night = forecast.night(id) {
                        NightHoursView(
                            night: night, display: display, isStale: forecast.summary.isStale,
                            isTonight: night.id == forecast.summary.night.id
                        )
                    }
                }
            case .setUp:
                WatchMessageView(text: Text("Open Astro Forecast on your iPhone", comment: "Apple Watch: no places or settings have arrived from the iPhone yet"))
            case .loading:
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Loading forecast…", comment: "Shown while the forecast loads")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            case .unavailable:
                WatchMessageView(text: WatchText.cantUpdate)
            case .noDarkHours:
                WatchMessageView(text: Text("No dark hours tonight", comment: "Widget: the forecast loaded, but the sky never gets dark (e.g. the midnight sun)"))
            }
        }
        .task(id: store.snapshot) {
            await model.refresh(snapshot: store.snapshot)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await model.refresh(snapshot: store.snapshot) }
        }
    }
}

/// A message in place of the forecast.
private struct WatchMessageView: View {
    let text: Text

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "moon.stars")
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            text
                .font(.body)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal)
    }
}

/// Text shared by the watch's screens. The keys and comments are the widget's.
enum WatchText {
    static var tonight: Text {
        Text("Tonight", comment: "Widget title: tonight's observing conditions")
    }

    static var cantUpdate: Text {
        Text("Can’t update", comment: "Widget: the forecast could not be fetched and the one shown is old (or there is none)")
    }
}
