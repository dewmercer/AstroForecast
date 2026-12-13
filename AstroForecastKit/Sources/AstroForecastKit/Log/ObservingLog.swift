// AstroForecastKit/Sources/AstroForecastKit/Log/ObservingLog.swift
//
// Purpose:
//   The observing log: entries, deletion tombstones, their JSON storage format, and the merge rule
//   used by local storage and iCloud sync.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// One observing session: when and where, what the forecast said, how the sky really was, and notes.
public struct LogEntry: Codable, Identifiable, Equatable, Sendable {
    /// The entry's id, stable across devices.
    public var id: UUID
    /// When the session took place.
    public var date: Date
    /// The place's name when the entry was made.
    public var placeName: String
    /// The place's id, or nil when it wasn't a saved place.
    public var placeID: UUID?
    /// The forecast for that night when the entry was made, to compare with what was seen.
    public var forecastPlanetary: Rating?
    /// The deep-sky forecast for that night, or nil.
    public var forecastDeepSky: Rating?
    /// The observer's own ratings of the night.
    public var seeing: Rating?
    /// The observer's transparency rating, or nil.
    public var transparency: Rating?
    /// What was observed.
    public var targets: String
    /// Free-form notes.
    public var notes: String
    /// The last edit; the later edit wins when copies of an entry meet.
    public var modified: Date

    /// Creates an entry.
    /// - Parameters:
    ///   - id: Its id; a new one by default.
    ///   - date: When the session took place.
    ///   - placeName: The place's name.
    ///   - placeID: The place's id, or nil.
    ///   - forecastPlanetary: The planetary forecast, or nil.
    ///   - forecastDeepSky: The deep-sky forecast, or nil.
    ///   - seeing: The observer's seeing rating, or nil.
    ///   - transparency: The observer's transparency rating, or nil.
    ///   - targets: What was observed.
    ///   - notes: Notes.
    ///   - modified: When it was last edited.
    public init(id: UUID = UUID(), date: Date, placeName: String, placeID: UUID? = nil,
                forecastPlanetary: Rating? = nil, forecastDeepSky: Rating? = nil, seeing: Rating? = nil,
                transparency: Rating? = nil, targets: String = "", notes: String = "", modified: Date) {
        self.id = id
        self.date = date
        self.placeName = placeName
        self.placeID = placeID
        self.forecastPlanetary = forecastPlanetary
        self.forecastDeepSky = forecastDeepSky
        self.seeing = seeing
        self.transparency = transparency
        self.targets = targets
        self.notes = notes
        self.modified = modified
    }

    /// The JSON keys.
    private enum CodingKeys: String, CodingKey {
        case id, date, placeName, placeID, forecastPlanetary, forecastDeepSky, seeing, transparency, targets, notes,
             modified
    }

    /// Only the id, date, place name and modification date are required, so entries from other versions read.
    /// Ratings that don't decode read as nil, and missing text as empty.
    /// - Parameter decoder: The decoder.
    /// - Throws: `DecodingError` when the id, date, place name or modification date is missing or malformed.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            date: try c.decode(Date.self, forKey: .date),
            placeName: try c.decode(String.self, forKey: .placeName),
            placeID: try c.decodeIfPresent(UUID.self, forKey: .placeID),
            forecastPlanetary: try? c.decodeIfPresent(Rating.self, forKey: .forecastPlanetary),
            forecastDeepSky: try? c.decodeIfPresent(Rating.self, forKey: .forecastDeepSky),
            seeing: try? c.decodeIfPresent(Rating.self, forKey: .seeing),
            transparency: try? c.decodeIfPresent(Rating.self, forKey: .transparency),
            targets: (try? c.decodeIfPresent(String.self, forKey: .targets)) ?? "",
            notes: (try? c.decodeIfPresent(String.self, forKey: .notes)) ?? "",
            modified: try c.decode(Date.self, forKey: .modified)
        )
    }
}

/// A deleted entry, remembered so other devices delete their copies instead of syncing them back.
public struct LogTombstone: Codable, Equatable, Sendable {
    /// The deleted entry's id.
    public var id: UUID
    /// When it was deleted.
    public var deleted: Date

    /// Creates a tombstone.
    /// - Parameters:
    ///   - id: The deleted entry's id.
    ///   - deleted: When it was deleted.
    public init(id: UUID, deleted: Date) {
        self.id = id
        self.deleted = deleted
    }
}

/// What a sync key holds: an entry, or the tombstone of a deleted one.
public enum LogRecord: Equatable, Sendable {
    /// A live entry.
    case entry(LogEntry)
    /// A deleted entry's tombstone.
    case deleted(LogTombstone)

    /// The entry's id, live or deleted.
    public var id: UUID {
        switch self {
        case let .entry(entry): entry.id
        case let .deleted(tombstone): tombstone.id
        }
    }
}

/// The log's storage format and merge rule, shared by local files and iCloud sync. Each entry syncs under its own
/// key ("log.<id>"), as JSON with dates in seconds since 1970; a deleted entry's key holds its tombstone.
public enum ObservingLog {
    /// The prefix of every log sync key.
    public static let keyPrefix = "log."

    /// How long a deletion is remembered: a device offline for longer can bring a deleted entry back.
    public static let tombstoneLifetime: TimeInterval = 90 * 86_400

    /// - Parameter id: An entry's id.
    /// - Returns: Its sync key, "log.<id>".
    public static func key(for id: UUID) -> String { keyPrefix + id.uuidString }

    /// - Parameter key: A sync key.
    /// - Returns: The entry id it names, or nil for a key that isn't a log key.
    public static func id(fromKey key: String) -> UUID? {
        guard key.hasPrefix(keyPrefix) else { return nil }
        return UUID(uuidString: String(key.dropFirst(keyPrefix.count)))
    }

    /// - Parameter entry: An entry.
    /// - Returns: Its JSON, or nil if it can't be encoded.
    public static func encode(_ entry: LogEntry) -> Data? { try? encoder.encode(entry) }
    /// - Parameter data: JSON.
    /// - Returns: The entry, or nil if it isn't one.
    public static func decode(_ data: Data) -> LogEntry? { try? decoder.decode(LogEntry.self, from: data) }
    /// - Parameter entries: Entries.
    /// - Returns: Their JSON array, or nil if they can't be encoded.
    public static func encode(_ entries: [LogEntry]) -> Data? { try? encoder.encode(entries) }
    /// - Parameter data: A JSON array.
    /// - Returns: The entries, or nil if it isn't a list of entries.
    public static func decodeAll(_ data: Data) -> [LogEntry]? { try? decoder.decode([LogEntry].self, from: data) }
    /// - Parameter tombstone: A tombstone.
    /// - Returns: Its JSON, or nil if it can't be encoded.
    public static func encode(_ tombstone: LogTombstone) -> Data? { try? encoder.encode(tombstone) }
    /// - Parameter tombstones: Tombstones.
    /// - Returns: Their JSON array, or nil if they can't be encoded.
    public static func encode(_ tombstones: [LogTombstone]) -> Data? { try? encoder.encode(tombstones) }
    /// - Parameter data: A JSON array.
    /// - Returns: The tombstones, or nil if it isn't a list of them.
    public static func decodeTombstones(_ data: Data) -> [LogTombstone]? {
        try? decoder.decode([LogTombstone].self, from: data)
    }

    /// An entry, else a tombstone (which lacks an entry's required fields), else nil.
    /// - Parameter data: A sync key's JSON value.
    /// - Returns: The record, or nil.
    public static func decodeRecord(_ data: Data) -> LogRecord? {
        if let entry = decode(data) { return .entry(entry) }
        return (try? decoder.decode(LogTombstone.self, from: data)).map(LogRecord.deleted)
    }

    /// Entries and tombstones from any number of copies, resolved: the later edit of each entry and the later
    /// deletion of each id win; a deletion removes every copy edited at or before it, and an edit after it keeps
    /// the entry (and drops the tombstone). Tombstones older than `tombstoneLifetime` are dropped.
    /// - Parameters:
    ///   - entries: Every copy of every entry.
    ///   - tombstones: Every tombstone.
    ///   - now: The current time, for expiring tombstones.
    /// - Returns: The surviving entries (newest observation first) and tombstones.
    public static func resolve(entries: [LogEntry], tombstones: [LogTombstone], now: Date)
        -> (entries: [LogEntry], tombstones: [LogTombstone]) {
        let live = merged(entries, [])
        var deletions: [UUID: LogTombstone] = [:]
        for tombstone in tombstones where now.timeIntervalSince(tombstone.deleted) <= tombstoneLifetime {
            if let existing = deletions[tombstone.id], existing.deleted >= tombstone.deleted { continue }
            deletions[tombstone.id] = tombstone
        }
        var kept: [LogEntry] = []
        for entry in live {
            if let tombstone = deletions[entry.id] {
                if tombstone.deleted >= entry.modified { continue }
                deletions[entry.id] = nil
            }
            kept.append(entry)
        }
        let remaining = deletions.values.sorted { $0.id.uuidString < $1.id.uuidString }
        return (kept, remaining)
    }

    /// Every entry from both lists once: of two copies the later edit wins (on a tie, the first list's).
    /// Newest observation first.
    /// - Parameters:
    ///   - first: One list.
    ///   - second: The other.
    /// - Returns: The merged entries.
    public static func merged(_ first: [LogEntry], _ second: [LogEntry]) -> [LogEntry] {
        var byID: [UUID: LogEntry] = [:]
        for entry in first + second {
            if let existing = byID[entry.id], existing.modified >= entry.modified { continue }
            byID[entry.id] = entry
        }
        return sorted(Array(byID.values))
    }

    /// Newest observation first; entries at the same time by id, so the order is stable.
    /// - Parameter entries: The entries.
    /// - Returns: Them sorted.
    public static func sorted(_ entries: [LogEntry]) -> [LogEntry] {
        entries.sorted { $0.date != $1.date ? $0.date > $1.date : $0.id.uuidString < $1.id.uuidString }
    }

    /// The log's encoder: dates in seconds since 1970, sorted keys.
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    /// The log's decoder: dates in seconds since 1970.
    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()
}
