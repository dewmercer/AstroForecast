// AstroForecastTests/MacRefreshTriggerTests.swift
//
// Purpose:
//   Tests for the Mac's refresh triggers (wake, network and timer), with throttling.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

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

    /// Test: Fires on each watched notification.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// Coming back to the app within `minimumInterval` of the last refresh does nothing (every Cmd-Tab used to
    /// refetch, geocode and reload the widgets); a new day always refreshes.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func throttlesQuickReturns() async throws {
        let center = NotificationCenter()
        let counter = Counter()
        var clock = Date(timeIntervalSince1970: 0)
        let trigger = MacRefreshTrigger(
            center: center, names: [.init("becameActive"), .init("dayChanged")], throttled: [.init("becameActive")],
            interval: 3600, minimumInterval: 900, now: { clock }
        ) { counter.count += 1 }
        defer { trigger.stop() }

        center.post(name: .init("becameActive"), object: nil)
        try await waitUntil { counter.count == 1 }
        clock = clock.addingTimeInterval(60)
        center.post(name: .init("becameActive"), object: nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(counter.count == 1)
        center.post(name: .init("dayChanged"), object: nil)
        try await waitUntil { counter.count == 2 }
        clock = clock.addingTimeInterval(901)
        center.post(name: .init("becameActive"), object: nil)
        try await waitUntil { counter.count == 3 }
    }

    /// The app's own trigger: when it becomes active again, and hourly.
    @Test func appTriggerWatchesBecomingActive() {
        #expect(MacRefreshTrigger.appNotifications.contains(NSNotification.Name("NSApplicationDidBecomeActiveNotification")))
        #expect(MacRefreshTrigger.hourly == 3600)
        #expect(MacRefreshTrigger.throttledNotifications == [NSNotification.Name("NSApplicationDidBecomeActiveNotification")])
        #expect(MacRefreshTrigger.quickReturn == 900)
    }
}
#endif
