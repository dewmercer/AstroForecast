#if os(macOS)
import Foundation
import Testing
@testable import AstroForecast

/// The Mac app's scene stays active while it is open, so it refreshes on these triggers instead.
@MainActor
struct MacRefreshTriggerTests {
    /// Counts the trigger's calls.
    @MainActor private final class Counter {
        var count = 0
    }

    @Test func firesOnEachWatchedNotification() async throws {
        let center = NotificationCenter()
        let counter = Counter()
        let trigger = MacRefreshTrigger(
            center: center, names: [.init("becameActive"), .init("dayChanged")], interval: 3600
        ) { counter.count += 1 }
        defer { trigger.stop() }

        center.post(name: .init("becameActive"), object: nil)
        try await waitUntil { counter.count == 1 }
        center.post(name: .init("dayChanged"), object: nil)
        try await waitUntil { counter.count == 2 }
        center.post(name: .init("somethingElse"), object: nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(counter.count == 2)
    }

    /// The timer covers a window left open overnight: tonight moves on at dawn, while the app stays active.
    @Test func firesOnTheInterval() async throws {
        let counter = Counter()
        let trigger = MacRefreshTrigger(center: NotificationCenter(), names: [], interval: 0.05) {
            counter.count += 1
        }
        try await waitUntil { counter.count >= 2 }
        trigger.stop()
        let stopped = counter.count
        try await Task.sleep(for: .milliseconds(150))
        #expect(counter.count == stopped)
    }

    /// The app's own trigger: when it becomes active again, and hourly.
    @Test func appTriggerWatchesBecomingActive() {
        #expect(MacRefreshTrigger.appNotifications.contains(NSNotification.Name("NSApplicationDidBecomeActiveNotification")))
        #expect(MacRefreshTrigger.hourly == 3600)
    }
}
#endif
