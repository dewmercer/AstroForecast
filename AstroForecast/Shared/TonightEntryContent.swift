import AstroForecastKit
import Foundation

/// What a Tonight widget shows. Built without WidgetKit, so the app's tests can cover it.
enum TonightEntryContent: Equatable, Sendable {
    case summary(TonightSummary)
    /// The app has not yet moved its places and settings into the App Group.
    case setUp
    /// There are no places at all.
    case chooseAPlace
    /// No forecast: the fetch failed with nothing cached, or no night ahead has dark hours.
    case unavailable

    /// Resolves the widget's place, fetches (or reuses the cache) and summarizes tonight, scored with
    /// the app's settings.
    static func makeContent(
        choice: WidgetPlaceChoice,
        places: (current: Place?, saved: [Place]),
        settings: SharedSettingsReader,
        fetch: (Coordinate) async throws -> (ForecastBundle, servedFromCacheAfterError: Bool),
        now: Date
    ) async -> TonightEntryContent {
        guard settings.hasMigrated else { return .setUp }
        guard let place = WidgetPlace.resolve(
            choice, current: places.current, saved: places.saved, appSelected: settings.selectedPlaceID
        ) else { return .chooseAPlace }
        guard let (bundle, servedFromCacheAfterError) = try? await fetch(place.coordinate) else { return .unavailable }
        let nights = ForecastBuilder.build(
            bundle, coordinate: place.coordinate, now: now,
            options: ScoringOptions(ignoreMoon: settings.ignoreMoonForDeepSky)
        )
        guard let summary = TonightSummary.make(
            place: place, nights: nights, fetchedAt: bundle.fetchedAt, fetchFailed: servedFromCacheAfterError, now: now
        ) else { return .unavailable }
        return .summary(summary)
    }
}
