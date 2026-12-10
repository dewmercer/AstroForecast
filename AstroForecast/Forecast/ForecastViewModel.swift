import AstroForecastKit
import Foundation
import Observation

/// Loads and builds the nightly forecasts for the selected place.
@MainActor @Observable
final class ForecastViewModel {
    enum State: Equatable {
        case noPlace
        case loading
        /// `isStale` is true when the network failed and the cached forecast was served instead.
        case loaded(nights: [NightForecast], fetchedAt: Date, isStale: Bool)
        case failed(OpenMeteoError)
    }

    /// `nil` selects the current location if there is one, else the first saved place.
    var selectedPlaceID: UUID?
    private(set) var state: State = .loading

    @ObservationIgnored private let client: OpenMeteoClient
    @ObservationIgnored private let places: PlaceStore
    @ObservationIgnored private let now: () -> Date
    /// The load in flight. A new load cancels it, so an older one finishing late cannot overwrite it.
    @ObservationIgnored private var currentLoad: Task<Void, Never>?
    /// The place whose nights `state` holds, when it is `.loaded`.
    @ObservationIgnored private var loadedPlaceID: UUID?

    init(client: OpenMeteoClient, places: PlaceStore, now: @escaping () -> Date = Date.init) {
        self.client = client
        self.places = places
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

    /// Loads the selected place, cancelling any load still in flight. Returns when this load finishes.
    func load(forceRefresh: Bool = false) async {
        currentLoad?.cancel()
        let task = Task { await performLoad(forceRefresh: forceRefresh) }
        currentLoad = task
        await task.value
    }

    private func performLoad(forceRefresh: Bool) async {
        guard let place = selectedPlace else {
            state = .noPlace
            return
        }
        // Reloading the place on screen keeps its nights visible (and the list's scroll position)
        // while it runs; a different place shows `.loading` rather than the wrong place's nights.
        if !isShowing(place) { state = .loading }

        let newState: State
        do {
            let result = try await client.forecast(for: place.coordinate, forceRefresh: forceRefresh)
            let nights = ForecastBuilder.build(result.bundle, coordinate: place.coordinate, now: now())
            newState = .loaded(
                nights: nights, fetchedAt: result.bundle.fetchedAt,
                isStale: result.servedFromCacheAfterError
            )
        } catch let error as OpenMeteoError {
            newState = .failed(error)
        } catch {
            newState = .failed(.offlineNoCache)
        }
        guard !Task.isCancelled else { return }
        state = newState
        loadedPlaceID = place.id
    }

    private func isShowing(_ place: Place) -> Bool {
        guard case .loaded = state else { return false }
        return loadedPlaceID == place.id
    }
}
