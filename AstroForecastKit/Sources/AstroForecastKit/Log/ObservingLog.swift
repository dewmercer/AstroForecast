import Foundation

/// One observing session: when and where, what the forecast said, how the sky really was, and notes.
public struct LogEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// When the session took place.
    public var date: Date
    public var placeName: String
    public var placeID: UUID?
    /// The forecast for that night when the entry was made, to compare with what was seen.
    public var forecastPlanetary: Rating?
    public var forecastDeepSky: Rating?
    /// The observer's own ratings of the night.
    public var seeing: Rating?
    public var transparency: Rating?
    public var targets: String
    public var notes: String
    /// The last edit; the later edit wins when copies of an entry meet.
    public var modified: Date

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

    private enum CodingKeys: String, CodingKey {
        case id, date, placeName, placeID, forecastPlanetary, forecastDeepSky, seeing, transparency, targets, notes,
             modified
    }

    /// Only the id, date, place name and modification date are required, so entries from other versions read.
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

/// The log's storage format and merge rule, shared by local files and iCloud sync. Each entry syncs under its own
/// key ("log.<id>"), as JSON with dates in seconds since 1970.
public enum ObservingLog {
    public static let keyPrefix = "log."

    public static func key(for id: UUID) -> String { keyPrefix + id.uuidString }

    public static func id(fromKey key: String) -> UUID? {
        guard key.hasPrefix(keyPrefix) else { return nil }
        return UUID(uuidString: String(key.dropFirst(keyPrefix.count)))
    }

    public static func encode(_ entry: LogEntry) -> Data? { try? encoder.encode(entry) }
    public static func decode(_ data: Data) -> LogEntry? { try? decoder.decode(LogEntry.self, from: data) }
    public static func encode(_ entries: [LogEntry]) -> Data? { try? encoder.encode(entries) }
    public static func decodeAll(_ data: Data) -> [LogEntry]? { try? decoder.decode([LogEntry].self, from: data) }

    /// Every entry from both lists once: of two copies the later edit wins (on a tie, the first list's).
    /// Newest observation first.
    public static func merged(_ first: [LogEntry], _ second: [LogEntry]) -> [LogEntry] {
        var byID: [UUID: LogEntry] = [:]
        for entry in first + second {
            if let existing = byID[entry.id], existing.modified >= entry.modified { continue }
            byID[entry.id] = entry
        }
        return sorted(Array(byID.values))
    }

    /// Newest observation first; entries at the same time by id, so the order is stable.
    public static func sorted(_ entries: [LogEntry]) -> [LogEntry] {
        entries.sorted { $0.date != $1.date ? $0.date > $1.date : $0.id.uuidString < $1.id.uuidString }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()
}
