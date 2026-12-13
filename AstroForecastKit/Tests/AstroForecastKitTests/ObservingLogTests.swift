// AstroForecastKit/Tests/AstroForecastKitTests/ObservingLogTests.swift
//
// Purpose:
//   Tests for the observing log's storage format, merging and tombstones.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Observing Log.
struct ObservingLogTests {
    /// A log entry.
    /// - Parameters:
    ///   - id: Its id; a new one by default.
    ///   - day: Its observation day, as days after a fixed date.
    ///   - modified: Its modification time, seconds after a fixed date.
    ///   - notes: Its notes; empty by default.
    /// - Returns: The entry.
    private func entry(_ id: UUID = UUID(), day: Int, modified: TimeInterval, notes: String = "") -> LogEntry {
        LogEntry(id: id, date: Date(timeIntervalSince1970: Double(day) * 86_400), placeName: "Home",
                 notes: notes, modified: Date(timeIntervalSince1970: modified))
    }

    /// The union by id, the later edit of each entry winning, newest observation first.
    @Test func mergeKeepsTheLaterEditOfEachEntry() {
        let shared = UUID()
        let local = [entry(shared, day: 2, modified: 100, notes: "old"), entry(day: 1, modified: 50)]
        let remote = [entry(shared, day: 2, modified: 200, notes: "new"), entry(day: 3, modified: 10)]
        let merged = ObservingLog.merged(local, remote)
        #expect(merged.count == 3)
        #expect(merged.first { $0.id == shared }?.notes == "new")
        #expect(merged.map(\.date) == merged.map(\.date).sorted(by: >))
        #expect(ObservingLog.merged(remote, local) == merged)
    }

    /// Test: Entries round trip through their sync key.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func entriesRoundTripThroughTheirSyncKey() throws {
        let original = LogEntry(
            date: Date(timeIntervalSince1970: 1_800_000_000), placeName: "Dark site", placeID: UUID(),
            forecastPlanetary: .good, forecastDeepSky: .fair, seeing: .excellent, transparency: .poor,
            targets: "M42, Jupiter", notes: "Dew after midnight", modified: Date(timeIntervalSince1970: 1_800_000_100)
        )
        let key = ObservingLog.key(for: original.id)
        #expect(key.hasPrefix(ObservingLog.keyPrefix))
        #expect(ObservingLog.id(fromKey: key) == original.id)
        #expect(ObservingLog.id(fromKey: "clock") == nil)
        #expect(ObservingLog.decode(try #require(ObservingLog.encode(original))) == original)
    }

    /// An entry written with only the required fields (an older or a newer app may leave some out) still reads.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func sparseEntryDecodes() throws {
        let json = #"{"id":"11111111-2222-3333-4444-555555555555","date":1800000000,"placeName":"Home","modified":1800000000}"#
        let entry = try #require(ObservingLog.decode(Data(json.utf8)))
        #expect(entry.placeName == "Home" && entry.notes.isEmpty && entry.targets.isEmpty && entry.seeing == nil)
    }

    /// A tombstone.
    /// - Parameters:
    ///   - id: The deleted entry's id.
    ///   - deleted: When, seconds after a fixed date.
    /// - Returns: The tombstone.
    private func tombstone(_ id: UUID, at deleted: TimeInterval) -> LogTombstone {
        LogTombstone(id: id, deleted: Date(timeIntervalSince1970: deleted))
    }

    /// A deletion beats every copy edited before it; an edit after it brings the entry back.
    @Test func deletionsBeatEarlierEdits() {
        let a = UUID(), b = UUID()
        let now = Date(timeIntervalSince1970: 1_000)
        let resolved = ObservingLog.resolve(
            entries: [entry(a, day: 1, modified: 100), entry(b, day: 2, modified: 300)],
            tombstones: [tombstone(a, at: 200), tombstone(b, at: 200)], now: now)
        #expect(resolved.entries.map(\.id) == [b])
        #expect(resolved.tombstones.map(\.id) == [a])
    }

    /// Tombstones are kept for `tombstoneLifetime`, then dropped; of two, the later deletion is kept.
    @Test func oldTombstonesExpire() {
        let a = UUID(), b = UUID()
        let now = Date(timeIntervalSince1970: ObservingLog.tombstoneLifetime + 500)
        let resolved = ObservingLog.resolve(
            entries: [], tombstones: [tombstone(a, at: 100), tombstone(b, at: 400), tombstone(b, at: 600)], now: now)
        #expect(resolved.tombstones == [tombstone(b, at: 600)])
    }

    /// A sync key holds an entry or a tombstone.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func recordsRoundTrip() throws {
        let e = entry(day: 1, modified: 5)
        let t = tombstone(UUID(), at: 9)
        #expect(ObservingLog.decodeRecord(try #require(ObservingLog.encode(e))) == .entry(e))
        #expect(ObservingLog.decodeRecord(try #require(ObservingLog.encode(t))) == .deleted(t))
        #expect(ObservingLog.decode(try #require(ObservingLog.encode(t))) == nil)
    }
}
