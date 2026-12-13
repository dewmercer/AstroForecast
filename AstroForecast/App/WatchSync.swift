#if os(iOS)
import AstroForecastKit
import Foundation
import OSLog
import WatchConnectivity

/// Delivers an application context to the paired Apple Watch.
protocol WatchContextSending {
    func send(_ context: [String: Any]) throws
}

/// Sends the watch its snapshot, once per change. The sender keeps the latest context and re-sends it
/// when the watch state changes.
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

/// The parts of `WCSession` the sender uses. Injected, so tests can drive the gates.
protocol WatchSession: AnyObject {
    var activationState: WCSessionActivationState { get }
    var isPaired: Bool { get }
    var isWatchAppInstalled: Bool { get }
    func updateApplicationContext(_ applicationContext: [String: Any]) throws
}

extension WCSession: WatchSession {}

/// The real sender: one `WCSession`, activated once. It keeps the latest context for good and sends it
/// whenever the session is activated with a paired watch that has the app installed: on each send, on
/// activation and when the watch state changes, so a reinstalled watch app or a newly paired watch
/// gets it too. Sends run one at a time under the lock, each with the latest context, so an older
/// context can never overwrite a newer one; a failed send leaves it for the next try.
final class WCSessionSender: NSObject, WatchContextSending, WCSessionDelegate, @unchecked Sendable {
    /// Guards `latest` and is held across each send.
    private let lock = NSLock()
    private var latest: [String: Any]?
    private let session: (any WatchSession)?

    /// Uses `session` as given, without making itself its delegate or activating it.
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

    func send(_ context: [String: Any]) throws {
        lock.lock()
        defer { lock.unlock() }
        latest = context
        try flushLocked()
    }

    private func flush() throws {
        lock.lock()
        defer { lock.unlock() }
        try flushLocked()
    }

    /// Sends the latest context if the watch can take it. The caller holds the lock.
    private func flushLocked() throws {
        guard let latest, let session, session.activationState == .activated, session.isPaired,
              session.isWatchAppInstalled
        else { return }
        try session.updateApplicationContext(latest)
    }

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

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        activationDidComplete()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        watchStateDidChange()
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
