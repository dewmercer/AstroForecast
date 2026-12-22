// AstroForecastKit/Sources/AstroForecastKit/Forecast/NightRatingOptions.swift
//
// Purpose:
//   The user's observing options that decide which hours rate a night: up to two observation windows,
//   whether twilight counts, and how many consecutive hours a night is scored by.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// A span of the night the user can observe in, in whole local hours of the place. The window from 19 to
/// 24 covers the hours starting 19:00 to 23:00; an end at or before the start runs past midnight
/// (22 to 2 covers 22:00, 23:00, 00:00 and 01:00), and an end equal to the start covers the whole day.
public struct ObservationWindow: Codable, Sendable, Equatable, Hashable {
    /// The hour the window opens, 0–23.
    public var startHour: Int
    /// The hour it closes, 1–24 (24 is midnight).
    public var endHour: Int

    /// Creates a window, clamping the hours into range.
    /// - Parameters:
    ///   - startHour: The opening hour, clamped to 0–23.
    ///   - endHour: The closing hour, clamped to 1–24.
    public init(startHour: Int, endHour: Int) {
        self.startHour = min(max(startHour, 0), 23)
        self.endHour = min(max(endHour, 1), 24)
    }

    /// The JSON keys.
    private enum CodingKeys: String, CodingKey { case startHour, endHour }

    /// Decodes a window through the clamping initializer.
    /// - Parameter decoder: The decoder.
    /// - Throws: `DecodingError` when either hour is missing or not an integer.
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
    /// - Parameter hour: The hour, 0–23.
    /// - Returns: True when it is in the window.
    public func contains(hour: Int) -> Bool {
        Self.wrapped(hour - startHour) < length
    }

    /// Wraps an hour count into 0–23.
    /// - Parameter hours: Any number of hours.
    /// - Returns: The count modulo 24, never negative.
    private static func wrapped(_ hours: Int) -> Int { ((hours % 24) + 24) % 24 }
}

/// How the user observes, which decides the hours a night's scores are taken from.
public struct NightRatingOptions: Codable, Sendable, Equatable {
    /// The most observation windows the user can set.
    public static let maximumWindows = 2
    /// The run lengths the user can choose.
    public static let consecutiveHoursRange = 1...8
    /// Deep sky is in twilight while the Sun is at or above this altitude, in degrees (astronomical twilight).
    public static let deepSkyTwilightAltitude = -18.0
    /// Planets are in twilight while the Sun is at or above this altitude, in degrees (civil twilight).
    public static let planetaryTwilightAltitude = -6.0

    /// The spans of the night to rate, at most `maximumWindows`; empty rates the whole night.
    public var windows: [ObservationWindow]
    /// Leave twilight hours out of the scores: the user observes only in full dark.
    public var ignoreTwilight: Bool
    /// The run of hours a night is scored by. 1 scores by the best window (`BestWindow.find`); more scores
    /// by the best average over that many consecutive rated hours, and a night without such a run has no score.
    public var consecutiveHours: Int

    /// Creates options; the defaults rate the whole night by its best window, as the app always did.
    /// - Parameters:
    ///   - windows: The windows; any beyond `maximumWindows` are dropped.
    ///   - ignoreTwilight: True to leave twilight hours out.
    ///   - consecutiveHours: The run length, clamped to `consecutiveHoursRange`.
    public init(windows: [ObservationWindow] = [], ignoreTwilight: Bool = false, consecutiveHours: Int = 1) {
        self.windows = Array(windows.prefix(Self.maximumWindows))
        self.ignoreTwilight = ignoreTwilight
        self.consecutiveHours = min(max(consecutiveHours, Self.consecutiveHoursRange.lowerBound),
                                    Self.consecutiveHoursRange.upperBound)
    }

    /// The JSON keys.
    private enum CodingKeys: String, CodingKey {
        case windows, ignoreTwilight, consecutiveHours
    }

    /// Missing keys take their defaults, so options saved by an older version still read.
    /// - Parameter decoder: The decoder.
    /// - Throws: `DecodingError` when a present key has the wrong type.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            windows: try c.decodeIfPresent([ObservationWindow].self, forKey: .windows) ?? [],
            ignoreTwilight: try c.decodeIfPresent(Bool.self, forKey: .ignoreTwilight) ?? false,
            consecutiveHours: try c.decodeIfPresent(Int.self, forKey: .consecutiveHours) ?? 1
        )
    }

    /// Whether the hour starting at `time` lies in one of the windows (always, with none).
    /// - Parameters:
    ///   - time: The hour's start.
    ///   - timeZone: The place's time zone, which the windows' hours are in.
    /// - Returns: True when the hour is in a window or there are none.
    public func isInWindows(_ time: Date, timeZone: TimeZone) -> Bool {
        guard !windows.isEmpty else { return true }
        let hour = Self.hour(of: time, timeZone: timeZone)
        return windows.contains { $0.contains(hour: hour) }
    }

    /// `items` split by window, in window order and keeping their own order; with no windows, all of them
    /// as one. An item in two overlapping windows is in both.
    /// - Parameters:
    ///   - items: The items (hours), in order.
    ///   - time: Reads an item's hour start.
    ///   - timeZone: The place's time zone.
    /// - Returns: One list per window, or a single list of everything with no windows.
    public func hoursByWindow<Item>(_ items: [Item], time: (Item) -> Date, timeZone: TimeZone) -> [[Item]] {
        guard !windows.isEmpty else { return [items] }
        let hours = items.map { Self.hour(of: time($0), timeZone: timeZone) }
        return windows.map { window in
            zip(items, hours).filter { window.contains(hour: $0.1) }.map(\.0)
        }
    }

    /// The local hour of a time.
    /// - Parameters:
    ///   - time: The time.
    ///   - timeZone: The time zone.
    /// - Returns: The hour, 0–23.
    private static func hour(of time: Date, timeZone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.component(.hour, from: time)
    }
}
