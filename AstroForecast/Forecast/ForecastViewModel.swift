// AstroForecast/Forecast/ForecastViewModel.swift
//
// Purpose:
//   The forecast screen's view model: loads the selected place's forecast, builds its nights, tracks
//   the selected and pushed night, applies widget links and prefetches the other places.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Observation

/// Loads and builds the nightly forecasts for the selected place.
@MainActor @Observable
final class ForecastViewModel {
    /// What the screen shows.
    enum State: Equatable {
        /// There is no place to forecast.
        case noPlace
        /// A forecast is loading.
        case loading
        /// `isStale` is true when the network failed and the cached forecast was served instead.
        case loaded(nights: [NightForecast], fetchedAt: Date, isStale: Bool)
        /// The forecast couldn't be fetched and nothing was cached.
        case failed(OpenMeteoError)
    }

    /// `nil` selects the current location if there is one, else the first saved place. Saved in the
    /// settings, so the app reopens on the place last viewed.
    var selectedPlaceID: UUID? {
        get { settings.selectedPlaceID }
        set { settings.selectedPlaceID = newValue }
    }
    /// What the screen shows.
    private(set) var state: State = .loading
    /// The night picked in the iPad sidebar. `nil`, or a night no longer selectable, shows the default.
    /// Cleared when another place's nights load.
    var selectedNightID: NightForecast.ID?
    /// The night pushed on the iPhone's navigation stack, so a widget link can open it. `nil` shows the list.
    var pushedNightID: NightForecast.ID?
    /// Whether the screen pushes nights (compact width) rather than selecting them in a sidebar. Set by the view.
    var pushesNights = true
    /// A widget link waiting for its place's nights to load. Applied when that load finishes, so a
    /// refresh that cancels the load the link started cannot lose it.
    var pendingNightLink: NightLink?
    /// The model forecasts are fetched from. Set by `AppModel`, which reloads after a change.
    var weatherModel = WeatherModel.bestMatch
    /// Changing the options rebuilds the nights on screen from the forecast already loaded, without a fetch.
    var scoringOptions = ScoringOptions() {
        didSet {
            guard scoringOptions != oldValue else { return }
            rebuild()
        }
    }

    /// The forecast client.
    @ObservationIgnored private let client: OpenMeteoClient
    /// The places.
    @ObservationIgnored private let places: PlaceStore
    /// The settings (the selected place is saved there).
    @ObservationIgnored private let settings: AppSettings
    /// The current time (replaceable in tests).
    @ObservationIgnored private let now: () -> Date
    /// The load in flight. A new load cancels it, so an older one finishing late cannot overwrite it.
    @ObservationIgnored private var currentLoad: Task<Void, Never>?
    /// The place whose nights `state` holds, when it is `.loaded`.
    @ObservationIgnored private var loadedPlaceID: UUID?
    /// The forecast and coordinate those nights were built from.
    @ObservationIgnored private var loadedSource: (bundle: ForecastBundle, coordinate: Coordinate)?
    /// The Bortle class (1 to 9, or nil) those nights were scored with.
    @ObservationIgnored private var loadedBortle: Int?
    /// Whether a load also warms the other places' caches (off in tests that count requests).
    @ObservationIgnored private let prefetchesOtherPlaces: Bool
    /// Warming the other places' caches, after the last load.
    @ObservationIgnored private(set) var prefetch: Task<Void, Never>?

    /// - Parameters:
    ///   - client: The forecast client.
    ///   - places: The places.
    ///   - settings: The settings.
    ///   - now: The current time; the system clock by default.
    ///   - prefetchesOtherPlaces: Whether loads warm the other places' caches; off by default.
    init(client: OpenMeteoClient, places: PlaceStore, settings: AppSettings, now: @escaping () -> Date = Date.init,
         prefetchesOtherPlaces: Bool = false) {
        self.prefetchesOtherPlaces = prefetchesOtherPlaces
        self.client = client
        self.places = places
        self.settings = settings
        self.now = now
    }

    /// The place being forecast. A selected id that no longer exists falls back to the default.
    var selectedPlace: Place? {
        let all = [places.current].compactMap { $0 } + places.saved
        if let id = selectedPlaceID, let place = all.first(where: { $0.id == id }) {
            return place
        }
        return all.first
    }

    /// The night the detail column shows: the selected one, else the default (see `night(selected:in:)`).
    var shownNight: NightForecast? {
        guard case let .loaded(nights, _, _) = state else { return nil }
        return Self.night(selected: selectedNightID, in: nights)
    }

    /// The selected night if it is listed and has dark hours, else tonight, or the first night with
    /// dark hours when tonight has none. `nil` when no night has dark hours.
    /// - Parameters:
    ///   - id: The selected night, or nil.
    ///   - nights: The nights.
    /// - Returns: The night to show, or nil.
    static func night(selected id: NightForecast.ID?, in nights: [NightForecast]) -> NightForecast? {
        NightForecast.defaultNight(selected: id, in: nights)
    }

    /// Loads the selected place, cancelling any load still in flight. Returns when this load finishes.
    /// - Parameter forceRefresh: True for a manual refresh.
    func load(forceRefresh: Bool = false) async {
        currentLoad?.cancel()
        let task = Task { await performLoad(forceRefresh: forceRefresh) }
        currentLoad = task
        await task.value
    }

    /// Fetches the selected place's forecast and updates the state, unless cancelled meanwhile.
    /// - Parameter forceRefresh: True for a manual refresh.
    private func performLoad(forceRefresh: Bool) async {
        guard let place = selectedPlace else {
            state = .noPlace
            return
        }
        // Reloading the place on screen keeps its nights visible (and the list's scroll position)
        // while it runs; a different place shows `.loading` rather than the wrong place's nights.
        if !isShowing(place) { state = .loading }

        let newState: State
        var source: (bundle: ForecastBundle, coordinate: Coordinate)?
        do {
            let result = try await client.forecast(for: place.coordinate, model: weatherModel, forceRefresh: forceRefresh)
            source = (result.bundle, place.coordinate)
            newState = .loaded(
                nights: nights(from: result.bundle, coordinate: place.coordinate, bortle: place.bortle),
                fetchedAt: result.bundle.fetchedAt,
                isStale: result.servedFromCacheAfterError
            )
        } catch let error as OpenMeteoError {
            newState = .failed(error)
        } catch {
            newState = .failed(.offlineNoCache)
        }
        guard !Task.isCancelled else { return }
        if loadedPlaceID != place.id {
            selectedNightID = nil
            pushedNightID = nil
        }
        state = newState
        loadedPlaceID = place.id
        loadedSource = source
        loadedBortle = place.bortle
        dropStalePush()
        applyPendingLink(for: place)
        if case .loaded(_, _, isStale: false) = newState { prefetchOtherPlaces(than: place) }
    }

    /// Fetches the other places' forecasts in the background, in one combined request, so switching to one is
    /// instant (and their widgets find a fresh cache).
    /// - Parameter place: The place just loaded.
    private func prefetchOtherPlaces(than place: Place) {
        guard prefetchesOtherPlaces else { return }
        let others = ([places.current].compactMap { $0 } + places.saved).filter { $0.id != place.id }.map(\.coordinate)
        guard !others.isEmpty else { return }
        let client = self.client, model = weatherModel
        prefetch?.cancel()
        prefetch = Task.detached(priority: .utility) { await client.prefetch(others, model: model) }
    }

    /// Clears the pushed night when it is no longer among the loaded nights.
    private func dropStalePush() {
        guard let id = pushedNightID else { return }
        if case let .loaded(nights, _, _) = state, nights.contains(where: { $0.id == id }) { return }
        pushedNightID = nil
    }

    /// Selects (and, on iPhone, pushes) the night a pending link names, once its place has loaded.
    /// A link for another place, or one that no loaded night matches, is dropped.
    /// - Parameter place: The place just loaded.
    private func applyPendingLink(for place: Place) {
        guard let link = pendingNightLink else { return }
        pendingNightLink = nil
        guard link.placeID == place.id else { return }
        guard case let .loaded(nights, _, _) = state,
              let night = nights.first(where: { link.matches($0, timeZone: $0.window.timeZone) && !$0.hours.isEmpty })
        else { return }
        selectedNightID = night.id
        pushedNightID = pushesNights ? night.id : nil
    }

    /// Call when the places change: rebuilds the nights on screen if their place's Bortle class changed.
    func placesChanged() {
        guard let id = loadedPlaceID, let place = place(id: id), place.bortle != loadedBortle else { return }
        rebuild()
    }

    /// Rebuilds the loaded nights with the current options and the place's Bortle class. A load in flight builds
    /// with them too.
    private func rebuild() {
        guard case let .loaded(_, fetchedAt, isStale) = state, let source = loadedSource else { return }
        let bortle = loadedPlaceID.flatMap(place(id:))?.bortle
        state = .loaded(
            nights: nights(from: source.bundle, coordinate: source.coordinate, bortle: bortle),
            fetchedAt: fetchedAt, isStale: isStale
        )
        loadedBortle = bortle
        dropStalePush()
    }

    /// - Parameter id: A place's id.
    /// - Returns: The place, or nil.
    private func place(id: UUID) -> Place? {
        ([places.current].compactMap { $0 } + places.saved).first { $0.id == id }
    }

    /// Builds the nights with the current options.
    /// - Parameters:
    ///   - bundle: The forecast.
    ///   - coordinate: The place.
    ///   - bortle: The place's Bortle class, or nil.
    /// - Returns: The nights.
    private func nights(from bundle: ForecastBundle, coordinate: Coordinate, bortle: Int?) -> [NightForecast] {
        var options = scoringOptions
        options.bortle = bortle
        return ForecastBuilder.build(bundle, coordinate: coordinate, now: now(), options: options)
    }

    /// - Parameter place: A place.
    /// - Returns: True when its nights are on screen.
    private func isShowing(_ place: Place) -> Bool {
        guard case .loaded = state else { return false }
        return loadedPlaceID == place.id
    }
}
