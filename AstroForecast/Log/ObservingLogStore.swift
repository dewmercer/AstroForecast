import AstroForecastKit
import Foundation
import Observation
import OSLog

/// What the log needs from iCloud's key-value store; a seam for tests.
protocol KeyValueSyncing: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data, forKey key: String)
    func removeObject(forKey key: String)
    var allKeys: [String] { get }
    @discardableResult func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: KeyValueSyncing {
    func set(_ data: Data, forKey key: String) { set(data as Any, forKey: key) }
    var allKeys: [String] { Array(dictionaryRepresentation.keys) }
}

/// The observing log: kept in a local file and, signed in to iCloud, synced through iCloud's key-value store with
/// the user's other devices (one key per entry; the later edit of an entry wins).
@MainActor @Observable
final class ObservingLogStore {
    /// Newest observation first.
    private(set) var entries: [LogEntry] = []

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let cloud: KeyValueSyncing?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var observer: NSObjectProtocol?

    /// `fileURL` nil keeps the log in memory; `cloud` nil keeps it on this device.
    init(fileURL: URL?, cloud: KeyValueSyncing?, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.cloud = cloud
        self.now = now
        if let fileURL, let data = try? Data(contentsOf: fileURL), let saved = ObservingLog.decodeAll(data) {
            entries = ObservingLog.sorted(saved)
        }
        mergeWithCloud()
    }

    /// Follows other devices' changes. Call once, for the store backed by the real iCloud store.
    func observeCloud(_ store: NSUbiquitousKeyValueStore) {
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main
        ) { [weak self] note in
            let keys = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String]
            MainActor.assumeIsolated {
                guard let self else { return }
                if let keys { self.cloudChanged(keys: keys) } else { self.mergeWithCloud() }
            }
        }
        store.synchronize()
    }

    /// Adds or replaces an entry, stamped with the time of the edit.
    func save(_ entry: LogEntry) {
        var entry = entry
        entry.modified = now()
        entries = ObservingLog.sorted(entries.filter { $0.id != entry.id } + [entry])
        persist()
        if let data = ObservingLog.encode(entry) { cloud?.set(data, forKey: ObservingLog.key(for: entry.id)) }
    }

    func delete(id: UUID) {
        entries.removeAll { $0.id == id }
        persist()
        cloud?.removeObject(forKey: ObservingLog.key(for: id))
    }

    /// Applies other devices' changes to these keys: a newer copy replaces ours, a removed key deletes the entry.
    func cloudChanged(keys: [String]) {
        guard let cloud else { return }
        var changed = false
        for key in keys {
            guard let id = ObservingLog.id(fromKey: key) else { continue }
            if let data = cloud.data(forKey: key), let remote = ObservingLog.decode(data) {
                let local = entries.first { $0.id == id }
                guard local.map({ remote.modified > $0.modified }) ?? true else { continue }
                entries = ObservingLog.sorted(entries.filter { $0.id != id } + [remote])
                changed = true
            } else if entries.contains(where: { $0.id == id }) {
                entries.removeAll { $0.id == id }
                changed = true
            }
        }
        if changed { persist() }
    }

    /// Merges iCloud's entries with ours, and sends iCloud the ones it lacks or has older copies of. An entry
    /// deleted on another device while this one was offline comes back: without tombstones a missing key can't
    /// be told from a new entry.
    private func mergeWithCloud() {
        guard let cloud else { return }
        let remote = cloud.allKeys.compactMap { key -> LogEntry? in
            guard ObservingLog.id(fromKey: key) != nil, let data = cloud.data(forKey: key) else { return nil }
            return ObservingLog.decode(data)
        }
        let merged = ObservingLog.merged(entries, remote)
        for entry in merged where !remote.contains(entry) {
            if let data = ObservingLog.encode(entry) { cloud.set(data, forKey: ObservingLog.key(for: entry.id)) }
        }
        if merged != entries {
            entries = merged
            persist()
        }
    }

    private func persist() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (ObservingLog.encode(entries) ?? Data()).write(to: fileURL, options: .atomic)
        } catch {
            Logger(subsystem: "org.davemercer.astroforecast", category: "ObservingLog")
                .error("Could not save the log: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension LogEntry {
    /// A new entry for the night on screen: at the start of its dark hours (else now), at its place, with its
    /// forecast. Without a night, a blank entry for now.
    static func draft(night: NightForecast?, place: Place?, now: Date) -> LogEntry {
        LogEntry(
            date: night?.window.darkInterval?.start ?? night?.window.darkHours.first ?? now,
            placeName: place?.name ?? "", placeID: place?.id,
            forecastPlanetary: night.flatMap { $0.hours.isEmpty ? nil : $0.planetary.rating },
            forecastDeepSky: night.flatMap { $0.hours.isEmpty ? nil : $0.deepSky.rating },
            modified: now
        )
    }
}
