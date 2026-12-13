// AstroForecastWatch/WatchStore.swift
//
// Purpose:
//   The watch's store of the iPhone's last snapshot, saved in the App Group, and the WatchConnectivity
//   receiver that applies new snapshots in order.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Observation
import OSLog
import WatchConnectivity

/// Tells WidgetKit that the complications' inputs changed. Injected, so tests can see the calls.
struct ComplicationReloader: Sendable {
    /// Rebuild every complication's timeline (a new snapshot or a new forecast).
    var reloadTimelines: @Sendable () -> Void
    /// Re-read the faces' place choices (a new snapshot may add or remove saved places).
    var invalidateRecommendations: @Sendable () -> Void

    /// Does nothing: for previews, the DEBUG sample and tests that don't care.
    static let none = ComplicationReloader(reloadTimelines: {}, invalidateRecommendations: {})
}

/// The last snapshot the iPhone sent: its places, selection and settings. Kept in the App Group so it
/// survives relaunches and the complications can read it.
@MainActor
@Observable
final class WatchStore {
    /// nil until the iPhone has sent one.
    private(set) var snapshot: WatchSnapshot?
    /// The snapshot file, or nil to keep it in memory.
    @ObservationIgnored private let fileURL: URL?
    /// Told when a new snapshot arrives, so the complications and their place choices follow it.
    @ObservationIgnored private let complications: ComplicationReloader

    /// Reads the saved snapshot, if any. A nil `fileURL` keeps the snapshot in memory only.
    /// - Parameters:
    ///   - fileURL: The snapshot file, or nil.
    ///   - complications: Reloads the complications; does nothing by default.
    init(fileURL: URL?, complications: ComplicationReloader = .none) {
        self.fileURL = fileURL
        self.complications = complications
        snapshot = fileURL.flatMap(WatchGroup.readSnapshot(from:))
    }

    /// Takes a received application context. One without a readable snapshot is ignored.
    /// - Parameter context: The application context.
    func receive(context: [String: Any]) {
        guard let snapshot = WatchSnapshot(context: context) else { return }
        apply(snapshot)
    }

    /// Adopts a new snapshot (an unchanged one is ignored), saves it and reloads the complications.
    /// - Parameter snapshot: The snapshot.
    func apply(_ snapshot: WatchSnapshot) {
        guard snapshot != self.snapshot else { return }
        self.snapshot = snapshot
        // Saved first, so the complications read the new snapshot when they reload.
        defer {
            complications.invalidateRecommendations()
            complications.reloadTimelines()
        }
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
        } catch {
            Logger(subsystem: "org.davemercer.astroforecast", category: "WatchStore")
                .error("Saving the snapshot failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// The parts of `WCSession` the receiver waits on. Injected, so tests can drive them.
protocol WatchReceivingSession: AnyObject {
    /// Whether the session is activated.
    var activationState: WCSessionActivationState { get }
    /// Whether the session has more content to deliver.
    var hasContentPending: Bool { get }
}

/// The real session.
extension WCSession: WatchReceivingSession {}

/// Receives the iPhone's application context and hands it to the store, in the order received. The
/// context already received is read at activation too, so one sent before the app launched is not missed.
final class WatchSessionReceiver: NSObject, WCSessionDelegate, @unchecked Sendable {
    /// The store contexts are applied to.
    private let store: WatchStore
    /// The session, or nil where unsupported.
    private let session: (any WatchReceivingSession)?

    /// Uses `session` as given, without making itself its delegate or activating it.
    @MainActor
    /// - Parameters:
    ///   - store: The store.
    ///   - session: The session, or nil.
    init(store: WatchStore, session: (any WatchReceivingSession)?) {
        self.store = store
        self.session = session
        super.init()
    }

    /// The default `WCSession`, if supported, with this receiver as its delegate.
    @MainActor
    /// - Parameter store: The store.
    convenience init(store: WatchStore) {
        let session = WCSession.isSupported() ? WCSession.default : nil
        self.init(store: store, session: session)
        session?.delegate = self
        session?.activate()
    }

    /// Applies the context already received, once activated.
    /// - Parameters:
    ///   - session: The session.
    ///   - activationState: Its state.
    ///   - error: Why activation failed, or nil.
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        deliver(session.receivedApplicationContext)
    }

    /// Applies a newly received context.
    /// - Parameters:
    ///   - session: The session.
    ///   - applicationContext: The context.
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(applicationContext)
    }

    /// Applies a context on the main queue. The queue is FIFO, so contexts are applied in the order
    /// they arrive and a newer one is never overwritten by an older one.
    /// - Parameter context: The context.
    func deliver(_ context: [String: Any]) {
        guard let snapshot = WatchSnapshot(context: context) else { return }
        let store = self.store
        DispatchQueue.main.async {
            MainActor.assumeIsolated { store.apply(snapshot) }
        }
    }

    /// For the WatchConnectivity background task: returns once the session is activated, has no more
    /// content to deliver, and every context delivered so far has been applied (saved, and the
    /// complications reloaded). Gives up after `timeout` or on cancellation, so the task always ends.
    /// - Parameters:
    ///   - pollInterval: How often to check the session; 100 ms by default.
    ///   - timeout: The longest wait; 10 s by default.
    func finishDeliveries(pollInterval: Duration = .milliseconds(100), timeout: Duration = .seconds(10)) async {
        guard let session else { return }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while session.activationState != .activated || session.hasContentPending, clock.now < deadline {
            // Stop when the system cancels the background task; a swallowed throw would spin.
            do { try await Task.sleep(for: pollInterval) } catch { break }
        }
        // Behind every apply already queued by `deliver`.
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}
