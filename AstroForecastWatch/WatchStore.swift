import AstroForecastKit
import Foundation
import Observation
import OSLog
import WatchConnectivity

/// The watch App Group, shared by the watch app and its complications: the iPhone's last snapshot and the
/// forecast cache. Separate from the iPhone's group, which the watch cannot read.
enum WatchGroup {
    static let identifier = "group.org.davemercer.astroforecast.watch"
    static let snapshotFileName = "snapshot.json"

    /// The group's container, or nil when the build lacks the entitlement.
    static func containerURL(fileManager: FileManager = .default) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    /// `<container>/Library/Application Support/snapshot.json`.
    static func snapshotURL(in container: URL) -> URL {
        container.appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(snapshotFileName)
    }

    /// `<container>/Library/Caches/forecasts`, the forecast cache's folder.
    static func forecastCacheDirectory(in container: URL) -> URL {
        container.appendingPathComponent("Library/Caches/forecasts", isDirectory: true)
    }
}

/// The last snapshot the iPhone sent: its places, selection and settings. Kept in the App Group so it
/// survives relaunches and the complications can read it.
@MainActor
@Observable
final class WatchStore {
    /// nil until the iPhone has sent one.
    private(set) var snapshot: WatchSnapshot?
    @ObservationIgnored private let fileURL: URL?

    /// Reads the saved snapshot, if any. A nil `fileURL` keeps the snapshot in memory only.
    init(fileURL: URL?) {
        self.fileURL = fileURL
        snapshot = fileURL.flatMap(Self.read(from:))
    }

    /// Takes a received application context. One without a readable snapshot is ignored.
    func receive(context: [String: Any]) {
        guard let snapshot = WatchSnapshot(context: context) else { return }
        apply(snapshot)
    }

    func apply(_ snapshot: WatchSnapshot) {
        guard snapshot != self.snapshot else { return }
        self.snapshot = snapshot
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
        } catch {
            Logger(subsystem: "org.davemercer.astroforecast", category: "WatchStore")
                .error("Saving the snapshot failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// A saved snapshot, or nil when there is none or it comes from a newer version.
    static func read(from url: URL) -> WatchSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WatchSnapshot.self, from: data),
              snapshot.version <= WatchSnapshot.currentVersion else { return nil }
        return snapshot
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
