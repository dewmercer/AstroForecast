import Foundation

/// A span of the night the user can observe in, in whole local hours of the place. The window from 19 to
/// 24 covers the hours starting 19:00 to 23:00; an end at or before the start runs past midnight
/// (22 to 2 covers 22:00, 23:00, 00:00 and 01:00), and an end equal to the start covers the whole day.
public struct ObservationWindow: Codable, Sendable, Equatable, Hashable {
    /// The hour the window opens, 0–23.
    public var startHour: Int
    /// The hour it closes, 1–24 (24 is midnight).
    public var endHour: Int

    public init(startHour: Int, endHour: Int) {
        self.startHour = min(max(startHour, 0), 23)
        self.endHour = min(max(endHour, 1), 24)
    }

    private enum CodingKeys: String, CodingKey { case startHour, endHour }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(startHour: try c.decode(Int.self, forKey: .startHour), endHour: try c.decode(Int.self, forKey: .endHour))
    }

    /// How many hours the window covers, 1–24.
    public var length: Int {
        let length = Self.wrapped(endHour - startHour)
        return length == 0 ? 24 : length
    }

    /// Whether the hour starting at `hour` (0–23) lies in the window.
    public func contains(hour: Int) -> Bool {
        Self.wrapped(hour - startHour) < length
    }

    private static func wrapped(_ hours: Int) -> Int { ((hours % 24) + 24) % 24 }
}

/// How the user observes, which decides the hours a night's scores are taken from.
public struct NightRatingOptions: Codable, Sendable, Equatable {
    public static let maximumWindows = 2
    public static let consecutiveHoursRange = 1...8
    /// Deep sky is in twilight while the Sun is at or above this altitude (astronomical twilight).
    public static let deepSkyTwilightAltitude = -18.0
    /// Planets are in twilight while the Sun is at or above this altitude (civil twilight).
    public static let planetaryTwilightAltitude = -6.0

    /// The spans of the night to rate, at most `maximumWindows`; empty rates the whole night.
    public var windows: [ObservationWindow]
    /// Leave twilight hours out of the scores: the user observes only in full dark.
    public var ignoreTwilight: Bool
    /// The run of hours a night is scored by. 1 scores by the best window (`BestWindow.find`); more scores
    /// by the best average over that many consecutive rated hours, and a night without such a run has no score.
    public var consecutiveHours: Int

    public init(windows: [ObservationWindow] = [], ignoreTwilight: Bool = false, consecutiveHours: Int = 1) {
        self.windows = Array(windows.prefix(Self.maximumWindows))
        self.ignoreTwilight = ignoreTwilight
        self.consecutiveHours = min(max(consecutiveHours, Self.consecutiveHoursRange.lowerBound),
                                    Self.consecutiveHoursRange.upperBound)
    }

    private enum CodingKeys: String, CodingKey {
        case windows, ignoreTwilight, consecutiveHours
    }

    /// Missing keys take their defaults, so options saved by an older version still read.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            windows: try c.decodeIfPresent([ObservationWindow].self, forKey: .windows) ?? [],
            ignoreTwilight: try c.decodeIfPresent(Bool.self, forKey: .ignoreTwilight) ?? false,
            consecutiveHours: try c.decodeIfPresent(Int.self, forKey: .consecutiveHours) ?? 1
        )
    }

    /// Whether the hour starting at `time` lies in one of the windows (always, with none).
    public func isInWindows(_ time: Date, timeZone: TimeZone) -> Bool {
        guard !windows.isEmpty else { return true }
        let hour = Self.hour(of: time, timeZone: timeZone)
        return windows.contains { $0.contains(hour: hour) }
    }

    /// `items` split by window, in window order and keeping their own order; with no windows, all of them
    /// as one. An item in two overlapping windows is in both.
    public func hoursByWindow<Item>(_ items: [Item], time: (Item) -> Date, timeZone: TimeZone) -> [[Item]] {
        guard !windows.isEmpty else { return [items] }
        let hours = items.map { Self.hour(of: time($0), timeZone: timeZone) }
        return windows.map { window in
            zip(items, hours).filter { window.contains(hour: $0.1) }.map(\.0)
        }
    }

    private static func hour(of time: Date, timeZone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.component(.hour, from: time)
    }
}
