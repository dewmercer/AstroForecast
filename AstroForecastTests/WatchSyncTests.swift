// AstroForecastTests/WatchSyncTests.swift
//
// Purpose:
//   Tests for sending the places and settings snapshot to the Apple Watch: what is sent, when, retries
//   and the session gates.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

#if os(iOS)
import AstroForecastKit
import CoreLocation
import Foundation
import Testing
import WatchConnectivity
@testable import AstroForecast

/// Records each context sent instead of sending it.
private final class FakeWatchSender: WatchContextSending {
    /// Every context sent, oldest first.
    private(set) var contexts: [[String: Any]] = []
    /// - Parameter context: The context.
    /// - Throws: Never.
    func send(_ context: [String: Any]) throws { contexts.append(context) }
    /// The snapshots sent.
    var snapshots: [WatchSnapshot] { contexts.compactMap { WatchSnapshot(context: $0) } }
}

/// Tests for Watch Sync.
@MainActor
struct WatchSyncTests {
    /// London.
    private let london = Place(name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!)

    /// Test: Sends on first update.
    @Test func sendsOnFirstUpdate() {
        let sender = FakeWatchSender()
        WatchSync(sender: sender).update(WatchSnapshot(saved: [london]))
        #expect(sender.snapshots == [WatchSnapshot(saved: [london])])
    }

    /// Test: Skips identical snapshot.
    @Test func skipsIdenticalSnapshot() {
        let sender = FakeWatchSender()
        let sync = WatchSync(sender: sender)
        sync.update(WatchSnapshot(saved: [london]))
        sync.update(WatchSnapshot(saved: [london]))
        #expect(sender.contexts.count == 1)
    }

    /// Test: Sends when places change.
    @Test func sendsWhenPlacesChange() {
        let sender = FakeWatchSender()
        let sync = WatchSync(sender: sender)
        sync.update(WatchSnapshot(saved: [london]))
        sync.update(WatchSnapshot(saved: [london, Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!)]))
        #expect(sender.contexts.count == 2)
    }

    /// Test: App model sends on settings change.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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
        model.settings.clock = .twentyFourHour
        try await waitUntil { sender.snapshots.last?.clockKey == "twentyFourHour" }
        model.settings.weatherModel = .ecmwf
        try await waitUntil { sender.snapshots.last?.weatherModelKey == "ecmwf_ifs025" }
        h.places.add(Place(name: "Odd", coordinate: Coordinate(latitude: 48.8566, longitude: 2.3522)!))
        try await waitUntil { sender.contexts.count == 6 }
        #expect(sender.snapshots.last?.saved.last?.coordinate == Coordinate(latitude: 48.86, longitude: 2.35))
    }
}

/// A `WCSession` stand-in: the gates are set by the test, and every context sent is recorded.
private final class FakeWatchSession: WatchSession, @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// The session's activation state.
    private var state: WCSessionActivationState = .notActivated
    /// Whether a watch is paired.
    private var paired = true
    /// Whether the watch app is installed.
    private var installed = true
    /// How many more sends throw.
    private var failures = 0
    /// Sends now running.
    private var inFlight = 0
    /// Whether two sends ever overlapped.
    private var overlapped = false
    /// Every context sent.
    private var contexts: [[String: Any]] = []
    /// Called inside `updateApplicationContext`, outside the lock: lets a test widen the race window.
    var onUpdate: @Sendable () -> Void = {}

    /// The session's activation state.
    var activationState: WCSessionActivationState {
        get { lock.withLock { state } }
        set { lock.withLock { state = newValue } }
    }
    /// Whether a watch is paired.
    var isPaired: Bool {
        get { lock.withLock { paired } }
        set { lock.withLock { paired = newValue } }
    }
    /// Whether the watch app is installed.
    var isWatchAppInstalled: Bool {
        get { lock.withLock { installed } }
        set { lock.withLock { installed = newValue } }
    }
    /// The next `count` sends throw.
    /// - Parameter count: How many; one by default.
    func failNext(_ count: Int = 1) { lock.withLock { failures = count } }
    /// Every context sent, oldest first.
    var sent: [[String: Any]] { lock.withLock { contexts } }
    /// The test's sequence numbers ("n") of the contexts sent.
    var sentNumbers: [Int] { sent.compactMap { $0["n"] as? Int } }
    /// Whether two sends ever ran at the same time.
    var sendsOverlapped: Bool { lock.withLock { overlapped } }

    /// Records a context, unless this send is set to fail.
    /// - Parameter applicationContext: The context.
    /// - Throws: `URLError(.cannotConnectToHost)` when set to fail.
    func updateApplicationContext(_ applicationContext: [String: Any]) throws {
        let fail: Bool = lock.withLock {
            inFlight += 1
            if inFlight > 1 { overlapped = true }
            if failures > 0 { failures -= 1; return true }
            return false
        }
        onUpdate()
        defer { lock.withLock { inFlight -= 1 } }
        if fail { throw URLError(.cannotConnectToHost) }
        lock.withLock { contexts.append(applicationContext) }
    }
}

/// Tests for WCSession Sender.
struct WCSessionSenderTests {
    /// Test: Holds until activated.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func holdsUntilActivated() throws {
        let session = FakeWatchSession()
        let sender = WCSessionSender(session: session)
        try sender.send(["n": 1])
        #expect(session.sent.isEmpty)
        session.activationState = .activated
        sender.activationDidComplete()
        #expect(session.sentNumbers == [1])
    }

    /// Test: Holds until paired with app installed.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func holdsUntilPairedWithAppInstalled() throws {
        let session = FakeWatchSession()
        session.activationState = .activated
        session.isPaired = false
        session.isWatchAppInstalled = false
        let sender = WCSessionSender(session: session)
        try sender.send(["n": 1])
        try sender.send(["n": 2])
        session.isPaired = true
        sender.watchStateDidChange()
        #expect(session.sent.isEmpty)
        session.isWatchAppInstalled = true
        sender.watchStateDidChange()
        // Only the latest is sent.
        #expect(session.sentNumbers == [2])
    }

    /// A reinstalled watch app, or a newly paired watch, gets the context sent before.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func resendsLatestOnWatchStateChangeAndActivation() throws {
        let session = FakeWatchSession()
        session.activationState = .activated
        let sender = WCSessionSender(session: session)
        try sender.send(["n": 1])
        #expect(session.sentNumbers == [1])
        sender.watchStateDidChange()
        #expect(session.sentNumbers == [1, 1])
        sender.activationDidComplete()
        #expect(session.sentNumbers == [1, 1, 1])
    }

    /// Test: Failed send is retried.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func failedSendIsRetried() throws {
        let session = FakeWatchSession()
        session.activationState = .activated
        let sender = WCSessionSender(session: session)
        session.failNext()
        #expect(throws: (any Error).self) { try sender.send(["n": 1]) }
        #expect(session.sent.isEmpty)
        sender.watchStateDidChange()
        #expect(session.sentNumbers == [1])

        // A failure in a delegate flush leaves it for the next one too.
        session.failNext()
        sender.activationDidComplete()
        sender.watchStateDidChange()
        #expect(session.sentNumbers == [1, 1])
    }

    /// The race between a delegate flush (on WCSession's queue) and a send (on the main actor): the
    /// flush is caught inside its send of the old context while the newer one is sent. The newer one
    /// must still be sent last, and the two sends must not overlap.
    @Test func newerContextIsNeverOverwritten() {
        let session = FakeWatchSession()
        let sender = WCSessionSender(session: session)
        try? sender.send(["n": 1])  // held: not activated yet
        session.activationState = .activated

        let flushInside = DispatchSemaphore(value: 0)
        let newerSent = DispatchSemaphore(value: 0)
        let once = Flag()
        session.onUpdate = {
            guard !once.isSet else { return }
            once.set()
            flushInside.signal()
            // Wait for the newer send; with sends one at a time it can't happen yet, so this times out.
            _ = newerSent.wait(timeout: .now() + 0.3)
        }
        let group = DispatchGroup()
        DispatchQueue.global().async(group: group) { sender.activationDidComplete() }
        flushInside.wait()
        DispatchQueue.global().async(group: group) {
            try? sender.send(["n": 2])
            newerSent.signal()
        }
        group.wait()

        #expect(!session.sendsOverlapped)
        #expect(session.sentNumbers == [1, 2])
    }
}

/// A thread-safe flag.
private final class Flag: @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// Whether the flag is set.
    private var value = false
    /// Whether the flag is set.
    var isSet: Bool { lock.withLock { value } }
    /// Sets the flag.
    func set() { lock.withLock { value = true } }
}

@MainActor
/// A location source with access denied.
private final class DeniedLocation: LocationProviding {
    /// Location access: denied.
    var authorization: CLAuthorizationStatus { .denied }
    /// Never authorized.
    var isAuthorized: Bool { false }
    /// Does nothing.
    func requestWhenInUse() {}
    /// - Returns: Never a fix.
    func currentCoordinate() async -> Coordinate? { nil }
    /// - Parameter coordinate: Ignored.
    /// - Returns: Never a name.
    func placeName(for coordinate: Coordinate) async -> String? { nil }
}
#endif
