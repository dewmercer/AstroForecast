// AstroForecast/App/WatchSync.swift
//
// Purpose:
//   iPhone only: sends the paired Apple Watch its snapshot of places and settings through
//   WatchConnectivity, once per change, re-sending when the watch state changes.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

#if os(iOS)
import AstroForecastKit
import Foundation
import OSLog
import WatchConnectivity

/// Delivers an application context to the paired Apple Watch.
protocol WatchContextSending {
    /// Delivers a context.
    /// - Parameter context: The application context.
    /// - Throws: The session's error when it can't be delivered.
    func send(_ context: [String: Any]) throws
}

/// Sends the watch its snapshot, once per change. The sender keeps the latest context and re-sends it
/// when the watch state changes.
@MainActor
final class WatchSync {
    /// Delivers contexts.
    private let sender: any WatchContextSending
    /// The last snapshot sent, or nil.
    private var lastSent: WatchSnapshot?

    /// - Parameter sender: Delivers contexts.
    init(sender: any WatchContextSending) {
        self.sender = sender
    }

    /// Sends the snapshot unless it equals the last one sent. A failed send is retried by the next update.
    /// - Parameter snapshot: The snapshot.
    func update(_ snapshot: WatchSnapshot) {
        guard snapshot != lastSent else { return }
        do {
            try sender.send(snapshot.encoded())
            lastSent = snapshot
        } catch {
            Logger(subsystem: "org.davemercer.astroforecast", category: "WatchSync")
                .error("Sending to the watch failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// The parts of `WCSession` the sender uses. Injected, so tests can drive the gates.
protocol WatchSession: AnyObject {
    /// Whether the session is activated.
    var activationState: WCSessionActivationState { get }
    /// Whether a watch is paired.
    var isPaired: Bool { get }
    /// Whether the watch app is installed.
    var isWatchAppInstalled: Bool { get }
    /// Sends a context.
    /// - Parameter applicationContext: The context.
    /// - Throws: The session's error.
    func updateApplicationContext(_ applicationContext: [String: Any]) throws
}

/// The real session.
extension WCSession: WatchSession {}

/// The real sender: one `WCSession`, activated once. It keeps the latest context for good and sends it
/// whenever the session is activated with a paired watch that has the app installed: on each send, on
/// activation and when the watch state changes, so a reinstalled watch app or a newly paired watch
/// gets it too. Sends run one at a time under the lock, each with the latest context, so an older
/// context can never overwrite a newer one; a failed send leaves it for the next try.
final class WCSessionSender: NSObject, WatchContextSending, WCSessionDelegate, @unchecked Sendable {
    /// Guards `latest` and is held across each send.
    private let lock = NSLock()
    /// The latest context, or nil before the first send.
    private var latest: [String: Any]?
    /// The session, or nil where WatchConnectivity isn't supported.
    private let session: (any WatchSession)?

    /// Uses `session` as given, without making itself its delegate or activating it.
    /// - Parameter session: The session, or nil.
    init(session: (any WatchSession)?) {
        self.session = session
        super.init()
    }

    /// The default `WCSession`, if supported, with this sender as its delegate.
    override convenience init() {
        let session = WCSession.isSupported() ? WCSession.default : nil
        self.init(session: session)
        session?.delegate = self
        session?.activate()
    }

    /// Keeps the context as the latest and sends it if the watch can take it.
    /// - Parameter context: The context.
    /// - Throws: The session's error when the send fails.
    func send(_ context: [String: Any]) throws {
        lock.lock()
        defer { lock.unlock() }
        latest = context
        try flushLocked()
    }

    /// Sends the latest context if the watch can take it, taking the lock.
    /// - Throws: The session's error when the send fails.
    private func flush() throws {
        lock.lock()
        defer { lock.unlock() }
        try flushLocked()
    }

    /// Sends the latest context if the watch can take it. The caller holds the lock.
    /// - Throws: The session's error when the send fails.
    private func flushLocked() throws {
        guard let latest, let session, session.activationState == .activated, session.isPaired,
              session.isWatchAppInstalled
        else { return }
        try session.updateApplicationContext(latest)
    }

    /// Sends the latest context, logging a failure.
    private func flushLoggingErrors() {
        do { try flush() } catch {
            Logger(subsystem: "org.davemercer.astroforecast", category: "WatchSync")
                .error("Sending to the watch failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The session finished activating.
    func activationDidComplete() {
        flushLoggingErrors()
    }

    /// The watch was paired or unpaired, or the watch app installed or removed.
    func watchStateDidChange() {
        flushLoggingErrors()
    }

    /// Sends the latest context once activated.
    /// - Parameters:
    ///   - session: The session.
    ///   - activationState: Its state.
    ///   - error: Why activation failed, or nil.
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        activationDidComplete()
    }

    /// Re-sends after a pairing or install change.
    /// - Parameter session: The session.
    func sessionWatchStateDidChange(_ session: WCSession) {
        watchStateDidChange()
    }

    /// Nothing to do while switching watches.
    /// - Parameter session: The session.
    func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Reactivates for the new watch.
    /// - Parameter session: The session.
    func sessionDidDeactivate(_ session: WCSession) {
        // After switching watches the new one needs a fresh activation.
        session.activate()
    }
}

/// The watch snapshot.
extension AppModel {
    /// What the watch needs. Saved places are rounded to 2 decimals (~1 km), as Open-Meteo requests are;
    /// the current location is already rounded by `PlaceStore`.
    /// - Returns: The snapshot of the current places and settings.
    func watchSnapshot() -> WatchSnapshot {
        WatchSnapshot(
            current: places.current,
            saved: places.saved.map {
                var place = $0
                place.coordinate = place.coordinate.rounded(toPlaces: 2)
                return place
            },
            selectedPlaceID: settings.selectedPlaceID,
            temperatureUnitKey: settings.temperatureUnit.flatMap(UnitKeys.key(for:)),
            speedUnitKey: settings.speedUnit.flatMap(UnitKeys.key(for:)),
            timeDisplayUTC: settings.timeDisplay == .utc,
            ignoreMoonForDeepSky: settings.ignoreMoonForDeepSky,
            nightRating: settings.nightRating == NightRatingOptions() ? nil : settings.nightRating,
            clockKey: settings.clock?.rawValue,
            weatherModelKey: settings.weatherModel == .bestMatch ? nil : settings.weatherModel.rawValue
        )
    }
}
#endif
