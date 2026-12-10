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
    /// Identifies the latest load, so an older one finishing late cannot overwrite it.
    @ObservationIgnored private var loadToken = UUID()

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

    func load(forceRefresh: Bool = false) async {
        let token = UUID()
        loadToken = token
        guard let place = selectedPlace else {
            state = .noPlace
            return
        }
        // A manual refresh keeps the current nights on screen while it runs.
        if !forceRefresh { state = .loading }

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
        guard loadToken == token else { return }
        state = newState
    }
}
