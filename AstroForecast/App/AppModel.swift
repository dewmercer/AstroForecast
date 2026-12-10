import AstroForecastKit
import Foundation
import Observation

/// Builds and owns the app's long-lived objects.
@MainActor @Observable
final class AppModel {
    let places: PlaceStore
    let location: LocationProvider
    let forecast: ForecastViewModel

    init() {
        let fileManager = FileManager.default
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]

        places = PlaceStore(fileURL: support.appendingPathComponent("places.json"))
        location = LocationProvider()
        let client = OpenMeteoClient(
            fetcher: URLSessionFetcher(),
            cache: ForecastCache(directory: caches.appendingPathComponent("forecasts", isDirectory: true))
        )
        forecast = ForecastViewModel(client: client, places: places)
    }

    /// Run on launch and whenever the scene becomes active.
    func refresh() async {
        if location.isAuthorized, let coordinate = await location.currentCoordinate() {
            let name = await location.placeName(for: coordinate)
            places.updateCurrentLocation(coordinate, name: name)
        }
        await forecast.load()
    }
}
