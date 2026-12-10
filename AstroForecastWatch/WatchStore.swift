import AstroForecastKit
import Foundation
import Observation
import OSLog
import WatchConnectivity

/// The last snapshot the iPhone sent: its places, selection and settings. Kept in the App Group so it
/// survives relaunches and the complications can read it.
@MainActor
@Observable
final class WatchStore {
    /// nil until the iPhone has sent one.
    private(set) var snapshot: WatchSnapshot?
    @ObservationIgnored private let fileURL: URL?
    /// Called when a new snapshot arrives, so the complications follow it.
    @ObservationIgnored private let reloadComplications: @Sendable () -> Void

    /// Reads the saved snapshot, if any. A nil `fileURL` keeps the snapshot in memory only.
    init(fileURL: URL?, reloadComplications: @escaping @Sendable () -> Void = {}) {
        self.fileURL = fileURL
        self.reloadComplications = reloadComplications
        snapshot = fileURL.flatMap(WatchGroup.readSnapshot(from:))
    }

    /// Takes a received application context. One without a readable snapshot is ignored.
    func receive(context: [String: Any]) {
        guard let snapshot = WatchSnapshot(context: context) else { return }
        apply(snapshot)
    }

    func apply(_ snapshot: WatchSnapshot) {
        guard snapshot != self.snapshot else { return }
        self.snapshot = snapshot
        // Saved first, so the complications read the new snapshot when they reload.
        defer { reloadComplications() }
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

/// Receives the iPhone's application context and hands it to the store. The context already received
/// is read at activation too, so one sent before the app launched is not missed.
final class WatchSessionReceiver: NSObject, WCSessionDelegate, @unchecked Sendable {
    private let store: WatchStore

    @MainActor
    init(store: WatchStore) {
        self.store = store
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        deliver(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(applicationContext)
    }

    private func deliver(_ context: [String: Any]) {
        guard let snapshot = WatchSnapshot(context: context) else { return }
        let store = self.store
        Task { @MainActor in store.apply(snapshot) }
    }
}
