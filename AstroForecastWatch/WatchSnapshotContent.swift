import AstroForecastKit
import Foundation

// The iPhone's snapshot as the watch app and its complications both read it.

/// The snapshot's display settings, with "Automatic" units resolved for the watch's region as the phone does.
struct WatchDisplay: Equatable, Sendable {
    let temperatureUnit: UnitTemperature
    let speedUnit: UnitSpeed
    let timeDisplay: TimeDisplay
    /// The phone's clock choice; nil follows the watch.
    let clock: ClockFormat?
    /// The locale times are formatted with, on that clock.
    let locale: Locale
    /// The phone's weather model.
    let weatherModel: WeatherModel

    init(snapshot: WatchSnapshot?, locale: Locale = .current) {
        temperatureUnit = UnitKeys.resolved(UnitKeys.temperatureUnit(forKey: snapshot?.temperatureUnitKey), locale: locale)
        speedUnit = UnitKeys.resolved(UnitKeys.speedUnit(forKey: snapshot?.speedUnitKey), locale: locale)
        timeDisplay = snapshot?.timeDisplayUTC == true ? .utc : .local
        clock = snapshot?.clockKey.flatMap(ClockFormat.init)
        self.locale = ClockFormat.locale(clock, base: locale)
        weatherModel = snapshot?.weatherModelKey.flatMap(WeatherModel.init) ?? .bestMatch
    }

    /// The zone to show a place's times in.
    func timeZone(for placeTimeZone: TimeZone) -> TimeZone {
        timeDisplay.timeZone(for: placeTimeZone)
    }
}

extension TonightEntryContent {
    /// A complication's content: the place chosen for it ("Same as app" follows the phone's selection),
    /// scored with the snapshot's settings. `.setUp` before the iPhone has sent a snapshot.
    static func makeContent(
        snapshot: WatchSnapshot?,
        choice: WidgetPlaceChoice,
        fetch: (Coordinate) async throws -> ForecastResult,
        now: Date
    ) async -> TonightEntryContent {
        guard let snapshot else { return .setUp }
        return await makeContent(
            choice: choice, places: (snapshot.current, snapshot.saved), appSelected: snapshot.selectedPlaceID,
            ignoreMoon: snapshot.ignoreMoonForDeepSky, nightRating: snapshot.nightRating ?? NightRatingOptions(),
            fetch: fetch, now: now
        )
    }
}
