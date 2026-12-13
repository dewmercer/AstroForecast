// AstroForecastKit/Sources/AstroForecastKit/Widget/NightLink.swift
//
// Purpose:
//   The night deep link (astroforecast://night?place=…&date=…): builds it, parses and validates it,
//   and matches it to a night.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// A deep link to one night at one place: `astroforecast://night?place=<uuid>&date=yyyy-MM-dd`.
/// The date is the night's evening date in the place's time zone.
public struct NightLink: Equatable, Sendable {
    /// The place's id.
    public let placeID: UUID
    /// Year, month and day only.
    public let date: DateComponents

    /// Creates a link to a night.
    /// - Parameters:
    ///   - placeID: The place's id.
    ///   - nightStart: The start of the night's window.
    ///   - timeZone: The place's time zone, which names the evening date.
    public init(placeID: UUID, nightStart: Date, timeZone: TimeZone) {
        self.placeID = placeID
        self.date = Self.day(of: nightStart, in: timeZone)
    }

    /// Parses a link, rejecting another scheme or host, a missing or malformed place or date, and impossible dates.
    /// - Parameter url: The URL opened.
    public init?(url: URL) {
        guard url.scheme == "astroforecast", url.host == "night",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let placeValue = items.first(where: { $0.name == "place" })?.value,
              let placeID = UUID(uuidString: placeValue),
              let dateValue = items.first(where: { $0.name == "date" })?.value else { return nil }
        let parts = dateValue.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        // Reject impossible dates such as 2026-02-30.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components),
              calendar.dateComponents([.year, .month, .day], from: date) == components else { return nil }
        self.placeID = placeID
        self.date = components
    }

    /// The link as a URL.
    public var url: URL {
        let day = String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
        var components = URLComponents()
        components.scheme = "astroforecast"
        components.host = "night"
        components.queryItems = [URLQueryItem(name: "place", value: placeID.uuidString),
                                 URLQueryItem(name: "date", value: day)]
        return components.url!
    }

    /// Whether the link points at a night.
    /// - Parameters:
    ///   - night: The night.
    ///   - timeZone: The place's time zone.
    /// - Returns: True when the night's evening date is the link's date.
    public func matches(_ night: NightForecast, timeZone: TimeZone) -> Bool {
        date == Self.day(of: night.window.start, in: timeZone)
    }

    /// The calendar day of an instant.
    /// - Parameters:
    ///   - instant: The instant.
    ///   - timeZone: The time zone.
    /// - Returns: Its year, month and day.
    private static func day(of instant: Date, in timeZone: TimeZone) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.dateComponents([.year, .month, .day], from: instant)
    }
}
