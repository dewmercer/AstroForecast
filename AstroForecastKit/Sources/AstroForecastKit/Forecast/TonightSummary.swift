// AstroForecastKit/Sources/AstroForecastKit/Forecast/TonightSummary.swift
//
// Purpose:
//   The glance summary the widgets, complications and watch show: tonight's night, the next two, and
//   whether the data is stale.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// What a glance surface (the widget) shows: tonight's night, the two after it, and how fresh the data is.
public struct TonightSummary: Sendable, Equatable {
    /// Cached data older than this, after a failed fetch, counts as stale.
    public static let staleAfter: TimeInterval = 6 * 3600

    /// The place's id.
    public let placeID: UUID
    /// The place's name.
    public let placeName: String
    /// The place's time zone.
    public let timeZone: TimeZone
    /// Tonight (or the first night with dark hours).
    public let night: NightForecast
    /// The (at most two) nights after `night`.
    public var nextNights: [NightForecast] { Array(laterNights.prefix(2)) }
    /// Every night after `night`, so `advanced()` can still show two.
    private let laterNights: [NightForecast]
    /// When the forecast was fetched.
    public let fetchedAt: Date
    /// True when a fetch failed and the data is older than `staleAfter`.
    public let isStale: Bool

    /// Picks tonight with the app's rule (`NightForecast.defaultNight`); `nil` when no night has dark hours.
    public static func make(place: Place, nights: [NightForecast], fetchedAt: Date,
                            /// - Parameters:
                            ///   - place: The place.
                            ///   - nights: Its nights, earliest first.
                            ///   - fetchedAt: When the forecast was fetched.
                            ///   - fetchFailed: True when the latest fetch failed and this is cached data.
                            ///   - now: The current time.
                            /// - Returns: The summary, or nil.
                            fetchFailed: Bool, now: Date) -> TonightSummary? {
        guard let night = NightForecast.defaultNight(selected: nil, in: nights) else { return nil }
        let following = nights.drop { $0.id != night.id }.dropFirst()
        return TonightSummary(
            placeID: place.id, placeName: place.name, timeZone: night.window.timeZone,
            night: night, laterNights: Array(following), fetchedAt: fetchedAt,
            isStale: fetchFailed && now.timeIntervalSince(fetchedAt) > staleAfter)
    }

    /// The summary once this night is over: the next night with dark hours becomes tonight, with the same
    /// fetch time and freshness. `nil` when no later night has dark hours.
    /// - Returns: The next night's summary, or nil.
    public func advanced() -> TonightSummary? {
        guard let next = laterNights.first(where: { !$0.hours.isEmpty }) else { return nil }
        let following = laterNights.drop { $0.id != next.id }.dropFirst()
        return TonightSummary(placeID: placeID, placeName: placeName, timeZone: timeZone, night: next,
                              laterNights: Array(following), fetchedAt: fetchedAt, isStale: isStale)
    }

    /// The same summary, shown as stale: for when the forecast outlives `staleAfter` before a reload.
    /// - Returns: A copy with `isStale` set.
    public func markedStale() -> TonightSummary {
        TonightSummary(placeID: placeID, placeName: placeName, timeZone: timeZone, night: night,
                       laterNights: laterNights, fetchedAt: fetchedAt, isStale: true)
    }
}
