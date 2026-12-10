import Foundation

/// What a glance surface (the widget) shows: tonight's night, the two after it, and how fresh the data is.
public struct TonightSummary: Sendable, Equatable {
    /// Cached data older than this, after a failed fetch, counts as stale.
    public static let staleAfter: TimeInterval = 6 * 3600

    public let placeID: UUID
    public let placeName: String
    public let timeZone: TimeZone
    public let night: NightForecast
    /// The (at most two) nights after `night`.
    public let nextNights: [NightForecast]
    public let fetchedAt: Date
    public let isStale: Bool

    /// Picks tonight with the app's rule (`NightForecast.defaultNight`); `nil` when no night has dark hours.
    public static func make(place: Place, nights: [NightForecast], fetchedAt: Date,
                            fetchFailed: Bool, now: Date) -> TonightSummary? {
        guard let night = NightForecast.defaultNight(selected: nil, in: nights) else { return nil }
        let following = nights.drop { $0.id != night.id }.dropFirst()
        return TonightSummary(
            placeID: place.id, placeName: place.name, timeZone: night.window.timeZone,
            night: night, nextNights: Array(following.prefix(2)), fetchedAt: fetchedAt,
            isStale: fetchFailed && now.timeIntervalSince(fetchedAt) > staleAfter)
    }

    /// The same summary, shown as stale: for when the forecast outlives `staleAfter` before a reload.
    public func markedStale() -> TonightSummary {
        TonightSummary(placeID: placeID, placeName: placeName, timeZone: timeZone, night: night,
                       nextNights: nextNights, fetchedAt: fetchedAt, isStale: true)
    }
}
