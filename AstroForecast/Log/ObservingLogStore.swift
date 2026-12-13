// AstroForecast/Log/ObservingLogStore.swift
//
// Purpose:
//   The app's observing log store: keeps the log in a local file and syncs it with the user's other
//   devices through iCloud's key-value store, with tombstones for deletions.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Observation
import OSLog

/// What the log needs from iCloud's key-value store; a seam for tests.
protocol KeyValueSyncing: AnyObject {
    /// - Parameter key: A key.
    /// - Returns: Its data, or nil.
    func data(forKey key: String) -> Data?
    /// Stores data under a key.
    /// - Parameters:
    ///   - data: The data.
    ///   - key: The key.
    func set(_ data: Data, forKey key: String)
    /// Removes a key.
    /// - Parameter key: The key.
    func removeObject(forKey key: String)
    /// Every key in the store.
    var allKeys: [String] { get }
    /// Pushes and pulls changes.
    /// - Returns: True when the store could synchronize.
    @discardableResult func synchronize() -> Bool
}

/// The real iCloud store.
extension NSUbiquitousKeyValueStore: KeyValueSyncing {
    /// Stores data under a key.
    /// - Parameters:
    ///   - data: The data.
    ///   - key: The key.
    func set(_ data: Data, forKey key: String) { set(data as Any, forKey: key) }
    /// Every key in the store.
    var allKeys: [String] { Array(dictionaryRepresentation.keys) }
}

/// The observing log: kept in a local file and, signed in to iCloud, synced through iCloud's key-value store with
/// the user's other devices (one key per entry; the later edit of an entry wins). A deleted entry's key holds a
/// tombstone for `ObservingLog.tombstoneLifetime`, so devices that were offline delete their copies too.
@MainActor @Observable
final class ObservingLogStore {
    /// Newest observation first.
    private(set) var entries: [LogEntry] = []
    /// Deletions still remembered, kept beside the log file.
    @ObservationIgnored private var tombstones: [LogTombstone] = []

    /// The log file, or nil to keep the log in memory.
    @ObservationIgnored private let fileURL: URL?
    /// The iCloud store, or nil to keep the log on this device.
    @ObservationIgnored private let cloud: KeyValueSyncing?
    /// The current time (replaceable in tests).
    @ObservationIgnored private let now: () -> Date
    /// The iCloud change observer.
    @ObservationIgnored private var observer: NSObjectProtocol?
    /// True when the log or tombstones file exists but couldn't be read at launch (protected data still locked, say):
    /// the files are then never written this session, so a log that looks empty can't replace the one on disk.
    @ObservationIgnored private var readFailed = false

    /// `fileURL` nil keeps the log in memory; `cloud` nil keeps it on this device.
    /// Loads the log and merges it with iCloud.
    /// - Parameters:
    ///   - fileURL: The log file, or nil.
    ///   - cloud: The iCloud store, or nil.
    ///   - now: The current time; the system clock by default.
    init(fileURL: URL?, cloud: KeyValueSyncing?, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.cloud = cloud
        self.now = now
        if let fileURL, let data = readFile(fileURL), let saved = ObservingLog.decodeAll(data) {
            entries = ObservingLog.sorted(saved)
        }
        if let url = tombstonesURL, let data = readFile(url),
           let saved = ObservingLog.decodeTombstones(data) {
            tombstones = saved
        }
        mergeWithCloud()
    }

    /// Follows other devices' changes. Call once, for the store backed by the real iCloud store.
    /// - Parameter store: The iCloud store.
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
    /// - Parameter entry: The entry.
    func save(_ entry: LogEntry) {
        var entry = entry
        entry.modified = now()
        entries = ObservingLog.sorted(entries.filter { $0.id != entry.id } + [entry])
        tombstones.removeAll { $0.id == entry.id }
        persist()
        if let data = ObservingLog.encode(entry) { cloud?.set(data, forKey: ObservingLog.key(for: entry.id)) }
    }

    /// Deletes an entry, leaving a tombstone locally and in iCloud.
    /// - Parameter id: The entry's id.
    func delete(id: UUID) {
        entries.removeAll { $0.id == id }
        let tombstone = LogTombstone(id: id, deleted: now())
        tombstones = tombstones.filter { $0.id != id } + [tombstone]
        persist()
        if let data = ObservingLog.encode(tombstone) { cloud?.set(data, forKey: ObservingLog.key(for: id)) }
    }

    /// Applies other devices' changes to these keys: a newer copy or a later deletion replaces ours, and a removed
    /// key (an older version's delete, or an expired tombstone) deletes the entry.
    /// - Parameter keys: The changed keys.
    func cloudChanged(keys: [String]) {
        guard let cloud else { return }
        var remoteEntries: [LogEntry] = []
        var remoteTombstones: [LogTombstone] = []
        var removed: Set<UUID> = []
        for key in keys {
            guard let id = ObservingLog.id(fromKey: key) else { continue }
            switch cloud.data(forKey: key).flatMap(ObservingLog.decodeRecord) {
            case let .entry(entry): remoteEntries.append(entry)
            case let .deleted(tombstone): remoteTombstones.append(tombstone)
            case nil: removed.insert(id)
            }
        }
        let resolved = ObservingLog.resolve(entries: entries.filter { !removed.contains($0.id) } + remoteEntries,
                                            tombstones: tombstones + remoteTombstones, now: now())
        apply(resolved)
    }

    /// Merges iCloud's records with ours (see `ObservingLog.resolve`), then makes iCloud match: entries and
    /// tombstones it lacks or holds older copies of are sent, and expired tombstones are removed.
    private func mergeWithCloud() {
        guard let cloud else { return }
        var remote: [UUID: LogRecord] = [:]
        for key in cloud.allKeys {
            guard ObservingLog.id(fromKey: key) != nil,
                  let record = cloud.data(forKey: key).flatMap(ObservingLog.decodeRecord) else { continue }
            remote[record.id] = record
        }
        let remoteEntries = remote.values.compactMap { if case let .entry(e) = $0 { e } else { nil } }
        let remoteTombstones = remote.values.compactMap { if case let .deleted(t) = $0 { t } else { nil } }
        let resolved = ObservingLog.resolve(entries: entries + remoteEntries, tombstones: tombstones + remoteTombstones,
                                            now: now())
        let wanted = resolved.entries.map(LogRecord.entry) + resolved.tombstones.map(LogRecord.deleted)
        for record in wanted where remote[record.id] != record {
            let data: Data? = switch record {
            case let .entry(entry): ObservingLog.encode(entry)
            case let .deleted(tombstone): ObservingLog.encode(tombstone)
            }
            if let data { cloud.set(data, forKey: ObservingLog.key(for: record.id)) }
        }
        let wantedIDs = Set(wanted.map(\.id))
        for id in remote.keys where !wantedIDs.contains(id) { cloud.removeObject(forKey: ObservingLog.key(for: id)) }
        apply(resolved)
    }

    /// Adopts a resolved log and saves it, if it changed.
    /// - Parameter resolved: The entries and tombstones.
    private func apply(_ resolved: (entries: [LogEntry], tombstones: [LogTombstone])) {
        guard resolved.entries != entries || resolved.tombstones != tombstones else { return }
        entries = resolved.entries
        tombstones = resolved.tombstones
        persist()
    }

    /// "observing-log.json" keeps its tombstones in "observing-log-deleted.json".
    private var tombstonesURL: URL? {
        fileURL.map {
            $0.deletingLastPathComponent()
                .appendingPathComponent($0.deletingPathExtension().lastPathComponent + "-deleted.json")
        }
    }

    /// Reads a file, setting `readFailed` when it exists but can't be read.
    /// - Parameter url: The file.
    /// - Returns: Its contents, or nil when it is missing or unreadable.
    private func readFile(_ url: URL) -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch {
            if FileManager.default.fileExists(atPath: url.path) { readFailed = true }
            return nil
        }
    }

    /// Writes the log and tombstone files; a failure is logged. Does nothing when they couldn't be read at launch.
    private func persist() {
        guard let fileURL, !readFailed else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (ObservingLog.encode(entries) ?? Data()).write(to: fileURL, options: .atomic)
            if let tombstonesURL { try (ObservingLog.encode(tombstones) ?? Data()).write(to: tombstonesURL, options: .atomic) }
        } catch {
            Logger(subsystem: "org.davemercer.astroforecast", category: "ObservingLog")
                .error("Could not save the log: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Drafting entries.
extension LogEntry {
    /// A new entry for the night on screen: at the start of its dark hours (else now), at its place, with its
    /// forecast. Without a night, a blank entry for now.
    /// - Parameters:
    ///   - night: The night on screen, or nil.
    ///   - place: Its place, or nil.
    ///   - now: The current time.
    /// - Returns: The draft entry.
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
