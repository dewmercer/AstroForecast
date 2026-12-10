#if os(iOS)
import AstroForecastKit
import Foundation
import OSLog
import WatchConnectivity

/// Delivers an application context to the paired Apple Watch.
protocol WatchContextSending {
    func send(_ context: [String: Any]) throws
}

/// Sends the watch its snapshot, once per change. The latest context is kept by the sender until the
/// watch can take it.
@MainActor
final class WatchSync {
    private let sender: any WatchContextSending
    private var lastSent: WatchSnapshot?

    init(sender: any WatchContextSending) {
        self.sender = sender
    }

    /// Sends the snapshot unless it equals the last one sent. A failed send is retried by the next update.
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

/// The real sender: one `WCSession`, activated once. Sends only when the session is activated with a
/// paired watch that has the app installed; until then it keeps the latest context and sends it on
/// activation or when the watch state changes.
final class WCSessionSender: NSObject, WatchContextSending, WCSessionDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [String: Any]?
    private let session: WCSession?

    override init() {
        session = WCSession.isSupported() ? WCSession.default : nil
        super.init()
        session?.delegate = self
        session?.activate()
    }

    func send(_ context: [String: Any]) throws {
        lock.lock()
        pending = context
        lock.unlock()
        try flush()
    }

    private func flush() throws {
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled
        else { return }
        lock.lock()
        let context = pending
        pending = nil
        lock.unlock()
        guard let context else { return }
        try session.updateApplicationContext(context)
    }

    private func flushLoggingErrors() {
        do { try flush() } catch {
            Logger(subsystem: "org.davemercer.astroforecast", category: "WatchSync")
                .error("Sending to the watch failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        flushLoggingErrors()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        flushLoggingErrors()
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // After switching watches the new one needs a fresh activation.
        session.activate()
    }
}

extension AppModel {
    /// What the watch needs. Saved places are rounded to 2 decimals (~1 km), as Open-Meteo requests are;
    /// the current location is already rounded by `PlaceStore`.
    func watchSnapshot() -> WatchSnapshot {
        WatchSnapshot(
            current: places.current,
            saved: places.saved.map {
                var place = $0
                place.coordinate = place.coordinate.rounded(toPlaces: 2)
                return place
            },
            selectedPlaceID: settings.selectedPlaceID,
            temperatureUnitKey: settings.temperatureUnit.flatMap(SharedSettingsReader.key(for:)),
            speedUnitKey: settings.speedUnit.flatMap(SharedSettingsReader.key(for:)),
            timeDisplayUTC: settings.timeDisplay == .utc,
            ignoreMoonForDeepSky: settings.ignoreMoonForDeepSky
        )
    }
}
#endif
