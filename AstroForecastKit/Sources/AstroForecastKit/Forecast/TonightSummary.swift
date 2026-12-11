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
    public var nextNights: [NightForecast] { Array(laterNights.prefix(2)) }
    /// Every night after `night`, so `advanced()` can still show two.
    private let laterNights: [NightForecast]
    public let fetchedAt: Date
    public let isStale: Bool

    /// Picks tonight with the app's rule (`NightForecast.defaultNight`); `nil` when no night has dark hours.
    public static func make(place: Place, nights: [NightForecast], fetchedAt: Date,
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
    public func advanced() -> TonightSummary? {
        guard let next = laterNights.first(where: { !$0.hours.isEmpty }) else { return nil }
        let following = laterNights.drop { $0.id != next.id }.dropFirst()
        return TonightSummary(placeID: placeID, placeName: placeName, timeZone: timeZone, night: next,
                              laterNights: Array(following), fetchedAt: fetchedAt, isStale: isStale)
    }

    /// The same summary, shown as stale: for when the forecast outlives `staleAfter` before a reload.
    public func markedStale() -> TonightSummary {
        TonightSummary(placeID: placeID, placeName: placeName, timeZone: timeZone, night: night,
                       laterNights: laterNights, fetchedAt: fetchedAt, isStale: true)
    }
}
