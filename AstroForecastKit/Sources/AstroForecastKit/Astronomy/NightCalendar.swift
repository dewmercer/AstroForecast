// AstroForecastKit/Sources/AstroForecastKit/Astronomy/NightCalendar.swift
//
// Purpose:
//   Splits time into noon-to-noon night windows in the place's time zone and works out how dark each
//   night gets, when it is dark, and which hours the Sun is below the horizon.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// How dark a night gets.
public enum Darkness: Sendable, Equatable {
    /// The Sun goes below −18°.
    case astronomical
    /// The Sun goes below −12° but not −18°.
    case nautical
    /// The Sun never goes below −12° (civil twilight at best, or midnight sun).
    case none
}

/// A noon-to-noon block in the place's time zone, named after its evening.
public struct NightWindow: Sendable, Equatable {
    /// Year, month and day of the evening, in `timeZone`.
    public var eveningDate: DateComponents
    /// Local noon on the evening date.
    public var start: Date
    /// Local noon on the following day.
    public var end: Date
    /// The place's time zone.
    public var timeZone: TimeZone
    /// How dark the night gets.
    public var darkness: Darkness
    /// When the Sun is below −18° (`.astronomical`) or −12° (`.nautical`); nil for `.none`.
    public var darkInterval: DateInterval?
    /// Top-of-hour instants in [start, end) when the Sun is below the horizon.
    public var darkHours: [Date]

    /// Creates a night window.
    /// - Parameters:
    ///   - eveningDate: The evening's year, month and day.
    ///   - start: Local noon on the evening.
    ///   - end: Local noon the next day.
    ///   - timeZone: The place's time zone.
    ///   - darkness: How dark it gets.
    ///   - darkInterval: When it is dark, or nil.
    ///   - darkHours: The top-of-hour instants with the Sun below the horizon.
    public init(eveningDate: DateComponents, start: Date, end: Date, timeZone: TimeZone,
                darkness: Darkness, darkInterval: DateInterval?, darkHours: [Date]) {
        self.eveningDate = eveningDate
        self.start = start
        self.end = end
        self.timeZone = timeZone
        self.darkness = darkness
        self.darkInterval = darkInterval
        self.darkHours = darkHours
    }

    /// The midnight inside the night: the start of the following day, in `timeZone`. Where the clocks go
    /// forward at midnight, the first moment of that day.
    public var midnight: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.startOfDay(for: end)
    }

    /// Whether the night has reached its morning, so it reads "This Morning" rather than "Tonight".
    /// - Parameter now: The current time.
    /// - Returns: True from `midnight` until the night ends at noon.
    public func isMorning(at now: Date) -> Bool {
        midnight <= now && now < end
    }
}

/// Builds night windows for a place.
public enum NightCalendar {
    /// The Sun altitude below which a night is astronomically dark, degrees.
    private static let astronomicalThreshold = -18.0
    /// The Sun altitude below which a night is nautically dark, degrees.
    private static let nauticalThreshold = -12.0
    /// How often the Sun's altitude is sampled: every 10 minutes.
    private static let sampleStep: TimeInterval = 600
    /// How closely a threshold crossing is found: within a minute.
    private static let crossingPrecision: TimeInterval = 60

    /// `count` consecutive nights, the first being the noon-to-noon block containing `now`.
    /// - Parameters:
    ///   - now: The current time.
    ///   - count: How many nights (a negative count gives none).
    ///   - timeZone: The place's time zone.
    ///   - coordinate: The place.
    /// - Returns: The windows, earliest first.
    public static func nights(
        containing now: Date, count: Int, timeZone: TimeZone, coordinate: Coordinate
    ) -> [NightWindow] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let firstStart = noonStartingBlock(containing: now, calendar: calendar)
        let boundaries = (0...max(count, 0)).map {
            calendar.date(byAdding: .day, value: $0, to: firstStart)!
        }
        return zip(boundaries, boundaries.dropFirst()).map { start, end in
            night(from: start, to: end, calendar: calendar, coordinate: coordinate)
        }
    }

    /// Local noon of the day `now` falls in, or of the previous day if `now` is before noon.
    /// - Parameters:
    ///   - now: The current time.
    ///   - calendar: A Gregorian calendar in the place's time zone.
    /// - Returns: The block's start.
    private static func noonStartingBlock(containing now: Date, calendar: Calendar) -> Date {
        let day = calendar.dateComponents([.year, .month, .day], from: now)
        let noon = calendar.date(
            from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        )!
        return now < noon ? calendar.date(byAdding: .day, value: -1, to: noon)! : noon
    }

    /// Builds one night window: samples the Sun, classifies the darkness and finds the dark span and hours.
    /// - Parameters:
    ///   - start: The window's start (local noon).
    ///   - end: Its end (the next local noon).
    ///   - calendar: A Gregorian calendar in the place's time zone.
    ///   - coordinate: The place.
    /// - Returns: The window.
    private static func night(
        from start: Date, to end: Date, calendar: Calendar, coordinate: Coordinate
    ) -> NightWindow {
        let altitude = { (date: Date) in Solar.altitude(at: date, coordinate: coordinate) }
        let samples = stride(from: start, to: end, by: sampleStep).map { ($0, altitude($0)) }
        let lowest = samples.map(\.1).min() ?? 0

        let darkness: Darkness
        let threshold: Double?
        if lowest < astronomicalThreshold {
            (darkness, threshold) = (.astronomical, astronomicalThreshold)
        } else if lowest < nauticalThreshold {
            (darkness, threshold) = (.nautical, nauticalThreshold)
        } else {
            (darkness, threshold) = (.none, nil)
        }

        let day = calendar.dateComponents([.year, .month, .day], from: start)
        return NightWindow(
            eveningDate: DateComponents(year: day.year, month: day.month, day: day.day),
            start: start,
            end: end,
            timeZone: calendar.timeZone,
            darkness: darkness,
            darkInterval: threshold.flatMap {
                darkInterval(below: $0, samples: samples, end: end, altitude: altitude)
            },
            darkHours: stride(from: start, to: end, by: 3600).filter { altitude($0) < 0 }
        )
    }

    /// The span from the first to the last sample below `threshold`, with each edge refined
    /// by bisection against its neighbouring sample. An edge stays at the window boundary
    /// when the Sun is already below the threshold there.
    /// - Parameters:
    ///   - threshold: The Sun altitude that counts as dark, degrees.
    ///   - samples: The sampled instants and Sun altitudes, in order.
    ///   - end: The window's end.
    ///   - altitude: Computes the Sun's altitude at an instant.
    /// - Returns: The dark span, or nil when no sample is below the threshold.
    private static func darkInterval(
        below threshold: Double,
        samples: [(Date, Double)],
        end: Date,
        altitude: (Date) -> Double
    ) -> DateInterval? {
        guard let first = samples.firstIndex(where: { $0.1 < threshold }),
              let last = samples.lastIndex(where: { $0.1 < threshold })
        else { return nil }
        let isDark = { (date: Date) in altitude(date) < threshold }

        let darkStart = first == 0
            ? samples[0].0
            : crossing(light: samples[first - 1].0, dark: samples[first].0, isDark: isDark)
        let darkEnd = last == samples.count - 1
            ? end
            : crossing(light: samples[last + 1].0, dark: samples[last].0, isDark: isDark)
        return DateInterval(start: darkStart, end: darkEnd)
    }

    /// Bisects between a light and a dark instant until they are within
    /// `crossingPrecision`, returning the dark side so the interval stays dark.
    /// - Parameters:
    ///   - light: An instant before the crossing (not dark).
    ///   - dark: An instant after it (dark).
    ///   - isDark: Tests whether an instant is dark.
    /// - Returns: The crossing, on the dark side.
    private static func crossing(light: Date, dark: Date, isDark: (Date) -> Bool) -> Date {
        var light = light, dark = dark
        while abs(dark.timeIntervalSince(light)) > crossingPrecision {
            let middle = Date(timeIntervalSince1970: (light.timeIntervalSince1970 + dark.timeIntervalSince1970) / 2)
            if isDark(middle) { dark = middle } else { light = middle }
        }
        return dark
    }
}
