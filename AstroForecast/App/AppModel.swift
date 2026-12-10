import AstroForecastKit
import Foundation
import Observation

/// Builds and owns the app's long-lived objects.
@MainActor @Observable
final class AppModel {
    let places: PlaceStore
    let location: any LocationProviding
    let forecast: ForecastViewModel
    let client: OpenMeteoClient
    let settings: AppSettings

    init(
        places: PlaceStore, location: any LocationProviding, forecast: ForecastViewModel, client: OpenMeteoClient,
        settings: AppSettings
    ) {
        self.client = client
        self.settings = settings
        self.places = places
        self.location = location
        self.forecast = forecast
        forgetMissingAlertPlace()
    }

    /// The app's real dependencies: files in Application Support and Caches, CoreLocation, Open-Meteo,
    /// and the standard user defaults.
    convenience init() {
        let fileManager = FileManager.default
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]

        let places = PlaceStore(fileURL: support.appendingPathComponent("places.json"))
        let client = OpenMeteoClient(
            fetcher: URLSessionFetcher(),
            cache: ForecastCache(directory: caches.appendingPathComponent("forecasts", isDirectory: true))
        )
        self.init(
            places: places, location: LocationProvider(),
            forecast: ForecastViewModel(client: client, places: places), client: client,
            settings: AppSettings()
        )
    }

    /// Deletes a saved place. An evening alert set for it falls back to the current location.
    func deletePlace(id: UUID) {
        places.delete(id: id)
        forgetMissingAlertPlace()
    }

    private func forgetMissingAlertPlace() {
        guard let id = settings.notificationRule.placeID, !places.saved.contains(where: { $0.id == id }) else { return }
        settings.notificationRule.placeID = nil
    }

    /// True while `refresh()` runs.
    @ObservationIgnored private var isRefreshing = false
    /// Set when `refresh()` is called during a run, so one more pass follows instead of overlapping.
    @ObservationIgnored private var refreshRequested = false

    /// Run on launch, whenever the scene becomes active, and when location access is granted.
    /// Calls made while a refresh is running are folded into a single follow-up pass.
    func refresh() async {
        guard !isRefreshing else {
            refreshRequested = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshRequested = false
            await refreshOnce()
        } while refreshRequested
    }

    private func refreshOnce() async {
        guard location.isAuthorized, let coordinate = await location.currentCoordinate() else {
            await forecast.load()
            return
        }
        // Store the new coordinate under the existing name, so the forecast loads without
        // waiting for reverse geocoding; the name follows when it resolves.
        let interimName = places.current?.name ?? Formatters.coordinate(coordinate, format: settings.coordinateFormat)
        places.updateCurrentLocation(coordinate, name: interimName)
        async let resolvedName = location.placeName(for: coordinate)
        await forecast.load()
        // A failed lookup keeps the existing name rather than replacing it with coordinates.
        if let name = await resolvedName {
            places.updateCurrentLocation(coordinate, name: name)
        }
    }
}
