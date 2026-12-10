#if os(iOS)
import AstroForecastKit
import CoreLocation
import Foundation
import Testing
@testable import AstroForecast

private final class FakeWatchSender: WatchContextSending {
    private(set) var contexts: [[String: Any]] = []
    func send(_ context: [String: Any]) throws { contexts.append(context) }
    var snapshots: [WatchSnapshot] { contexts.compactMap { WatchSnapshot(context: $0) } }
}

@MainActor
struct WatchSyncTests {
    private let london = Place(name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!)

    @Test func sendsOnFirstUpdate() {
        let sender = FakeWatchSender()
        WatchSync(sender: sender).update(WatchSnapshot(saved: [london]))
        #expect(sender.snapshots == [WatchSnapshot(saved: [london])])
    }

    @Test func skipsIdenticalSnapshot() {
        let sender = FakeWatchSender()
        let sync = WatchSync(sender: sender)
        sync.update(WatchSnapshot(saved: [london]))
        sync.update(WatchSnapshot(saved: [london]))
        #expect(sender.contexts.count == 1)
    }

    @Test func sendsWhenPlacesChange() {
        let sender = FakeWatchSender()
        let sync = WatchSync(sender: sender)
        sync.update(WatchSnapshot(saved: [london]))
        sync.update(WatchSnapshot(saved: [london, Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!)]))
        #expect(sender.contexts.count == 2)
    }

    @Test func appModelSendsOnSettingsChange() async throws {
        let h = try Harness()
        let sender = FakeWatchSender()
        let model = AppModel(
            places: h.places, location: DeniedLocation(), forecast: h.viewModel, client: h.client,
            settings: AppSettings(
                defaults: UserDefaults(suiteName: "WatchSyncTests-\(UUID().uuidString)")!,
                notificationCenter: FakeNotificationCenter()
            ),
            reloader: FakeWidgetReloader()
        )
        model.startWatchSync(WatchSync(sender: sender))
        #expect(sender.contexts.count == 1)

        model.settings.speedUnit = .knots
        try await waitUntil { sender.contexts.count == 2 }
        #expect(sender.snapshots.last?.speedUnitKey == "kn")
        model.settings.timeDisplay = .utc
        try await waitUntil { sender.contexts.count == 3 }
        #expect(sender.snapshots.last?.timeDisplayUTC == true)
        h.places.add(Place(name: "Odd", coordinate: Coordinate(latitude: 48.8566, longitude: 2.3522)!))
        try await waitUntil { sender.contexts.count == 4 }
        #expect(sender.snapshots.last?.saved.last?.coordinate == Coordinate(latitude: 48.86, longitude: 2.35))
    }
}

@MainActor
private final class DeniedLocation: LocationProviding {
    var authorization: CLAuthorizationStatus { .denied }
    var isAuthorized: Bool { false }
    func requestWhenInUse() {}
    func currentCoordinate() async -> Coordinate? { nil }
    func placeName(for coordinate: Coordinate) async -> String? { nil }
}
#endif
