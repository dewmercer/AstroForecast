// AstroForecastTests/ObservingLogStoreTests.swift
//
// Purpose:
//   Tests for the observing log store and its iCloud key-value sync and merge.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// iCloud's key-value store, in memory.
final class FakeKeyValueStore: KeyValueSyncing {
    /// The stored values.
    var values: [String: Data] = [:]
    /// - Parameter key: The key.
    /// - Returns: Its value, or nil.
    func data(forKey key: String) -> Data? { values[key] }
    /// - Parameters:
    ///   - data: The value.
    ///   - key: The key.
    func set(_ data: Data, forKey key: String) { values[key] = data }
    /// - Parameter key: The key.
    func removeObject(forKey key: String) { values[key] = nil }
    /// Every key.
    var allKeys: [String] { Array(values.keys) }
    /// - Returns: Always true.
    func synchronize() -> Bool { true }
}

/// Tests for Observing Log Store.
@MainActor
struct ObservingLogStoreTests {
    /// - Parameters:
    ///   - id: The entry's id; a new one by default.
    ///   - day: The day after 1970; 1 by default.
    ///   - modified: When it was last changed; 100 s after 1970 by default.
    ///   - notes: Its notes; none by default.
    /// - Returns: The entry.
    private func entry(_ id: UUID = UUID(), day: Int = 1, modified: TimeInterval = 100, notes: String = "") -> LogEntry {
        LogEntry(id: id, date: Date(timeIntervalSince1970: Double(day) * 86_400), placeName: "Home", notes: notes,
                 modified: Date(timeIntervalSince1970: modified))
    }

    /// Stores an entry as another device would.
    /// - Parameters:
    ///   - entry: The entry.
    ///   - cloud: The store.
    private func put(_ entry: LogEntry, in cloud: FakeKeyValueStore) {
        cloud.values[ObservingLog.key(for: entry.id)] = ObservingLog.encode(entry)
    }

    /// Test: Saved entries persist and sync.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func savedEntriesPersistAndSync() throws {
        let storage = TestStorage()
        let file = storage.root.appendingPathComponent("log.json")
        let cloud = FakeKeyValueStore()
        let store = ObservingLogStore(fileURL: file, cloud: cloud, now: { Date(timeIntervalSince1970: 500) })
        var new = entry(notes: "first light")
        store.save(new)
        #expect(store.entries.map(\.notes) == ["first light"])
        #expect(store.entries.first?.modified == Date(timeIntervalSince1970: 500))
        #expect(ObservingLog.decode(try #require(cloud.values[ObservingLog.key(for: new.id)]))?.notes == "first light")
        // Kept across launches, even without iCloud.
        #expect(ObservingLogStore(fileURL: file, cloud: nil).entries.map(\.id) == [new.id])

        new.notes = "edited"
        store.save(new)
        #expect(store.entries.map(\.notes) == ["edited"])

        store.delete(id: new.id)
        #expect(store.entries.isEmpty)
        // iCloud keeps a tombstone, so devices that still have the entry delete it too.
        let record = ObservingLog.decodeRecord(try #require(cloud.values[ObservingLog.key(for: new.id)]))
        #expect(record == .deleted(LogTombstone(id: new.id, deleted: Date(timeIntervalSince1970: 500))))
        #expect(ObservingLogStore(fileURL: file, cloud: nil).entries.isEmpty)
    }

    /// A device that was offline when an entry was deleted elsewhere drops it at launch instead of re-sending it.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func deletionWhileOfflineSticks() throws {
        let storage = TestStorage()
        let file = storage.root.appendingPathComponent("log.json")
        let kept = entry(modified: 100)
        ObservingLogStore(fileURL: file, cloud: nil).save(kept)  // modified "now", so later than 100
        let saved = try #require(ObservingLogStore(fileURL: file, cloud: nil).entries.first)

        let cloud = FakeKeyValueStore()
        let deleted = LogTombstone(id: kept.id, deleted: saved.modified.addingTimeInterval(60))
        cloud.values[ObservingLog.key(for: kept.id)] = ObservingLog.encode(deleted)
        let store = ObservingLogStore(fileURL: file, cloud: cloud, now: { saved.modified.addingTimeInterval(120) })
        #expect(store.entries.isEmpty)
        #expect(ObservingLog.decodeRecord(try #require(cloud.values[ObservingLog.key(for: kept.id)])) == .deleted(deleted))
        // And the deletion is remembered on this device, so a stale copy arriving later stays deleted.
        put(saved, in: cloud)
        store.cloudChanged(keys: [ObservingLog.key(for: kept.id)])
        #expect(store.entries.isEmpty)
    }

    /// Expired tombstones are removed from iCloud.
    @Test func expiredTombstonesAreCleared() {
        let cloud = FakeKeyValueStore()
        let id = UUID()
        cloud.values[ObservingLog.key(for: id)] = ObservingLog.encode(LogTombstone(id: id, deleted: Date(timeIntervalSince1970: 0)))
        _ = ObservingLogStore(fileURL: nil, cloud: cloud,
                              now: { Date(timeIntervalSince1970: ObservingLog.tombstoneLifetime + 1) })
        #expect(cloud.values.isEmpty)
    }

    /// At launch the local log and iCloud's are merged both ways.
    @Test func launchMergesLocalAndCloud() {
        let storage = TestStorage()
        let file = storage.root.appendingPathComponent("log.json")
        let offline = entry(day: 1)
        ObservingLogStore(fileURL: file, cloud: nil).save(offline)

        let cloud = FakeKeyValueStore()
        let fromOtherDevice = entry(day: 2)
        put(fromOtherDevice, in: cloud)
        cloud.values["clock"] = Data()  // not a log key: left alone

        let store = ObservingLogStore(fileURL: file, cloud: cloud)
        #expect(Set(store.entries.map(\.id)) == [offline.id, fromOtherDevice.id])
        #expect(cloud.values[ObservingLog.key(for: offline.id)] != nil)
    }

    /// Another device's edit arrives: a newer copy replaces ours, an older one doesn't, a removed key deletes.
    @Test func externalChangesApply() {
        let cloud = FakeKeyValueStore()
        let store = ObservingLogStore(fileURL: nil, cloud: cloud)
        let id = UUID()
        store.save(entry(id, notes: "mine"))
        let saved = store.entries[0]

        put(entry(id, modified: saved.modified.timeIntervalSince1970 - 10, notes: "stale"), in: cloud)
        store.cloudChanged(keys: [ObservingLog.key(for: id)])
        #expect(store.entries.map(\.notes) == ["mine"])

        put(entry(id, modified: saved.modified.timeIntervalSince1970 + 10, notes: "theirs"), in: cloud)
        store.cloudChanged(keys: [ObservingLog.key(for: id)])
        #expect(store.entries.map(\.notes) == ["theirs"])

        cloud.values[ObservingLog.key(for: id)] = ObservingLog.encode(
            LogTombstone(id: id, deleted: saved.modified.addingTimeInterval(20)))
        store.cloudChanged(keys: [ObservingLog.key(for: id)])
        #expect(store.entries.isEmpty)

        // An older version deletes by removing the key.
        store.save(entry(id, notes: "again"))
        cloud.values[ObservingLog.key(for: id)] = nil
        store.cloudChanged(keys: [ObservingLog.key(for: id)])
        #expect(store.entries.isEmpty)
    }

    /// A new entry starts from the night on screen: its date, place and forecast.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func draftTakesTheNightOnScreen() throws {
        let h = try CloudyThenClear.harness()
        let night = ForecastBuilder.build(
            CloudyThenClear.bundle(fetchedAt: CloudyThenClear.afternoon), coordinate: h.london.coordinate,
            now: CloudyThenClear.afternoon
        )[1]
        let draft = LogEntry.draft(night: night, place: h.london, now: CloudyThenClear.afternoon)
        #expect(draft.placeName == "London" && draft.placeID == h.london.id)
        #expect(draft.forecastDeepSky == night.deepSky.rating && draft.forecastPlanetary == night.planetary.rating)
        // Placed at the start of the night's dark hours.
        #expect(draft.date == night.window.darkInterval?.start)
        let blank = LogEntry.draft(night: nil, place: nil, now: CloudyThenClear.afternoon)
        #expect(blank.placeName.isEmpty && blank.date == CloudyThenClear.afternoon && blank.forecastDeepSky == nil)
    }

    /// Test: A log file that exists but can't be read is left alone, so a save can't replace it.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func leavesAnUnreadableLogAlone() throws {
        let storage = TestStorage()
        let file = storage.root.appendingPathComponent("log.json")
        let kept = entry(notes: "kept")
        ObservingLogStore(fileURL: file, cloud: nil).save(kept)
        let before = try Data(contentsOf: file)
        let manager = FileManager.default
        try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        try #require((try? Data(contentsOf: file)) == nil, "the file must be unreadable for this test")

        let store = ObservingLogStore(fileURL: file, cloud: nil)
        #expect(store.entries.isEmpty)
        store.save(entry(notes: "new"))
        #expect(store.entries.map(\.notes) == ["new"])

        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        #expect(try Data(contentsOf: file) == before)
        #expect(ObservingLogStore(fileURL: file, cloud: nil).entries.map(\.id) == [kept.id])
    }
}
