import AstroForecastKit
import CoreLocation
import Foundation
import Testing
@testable import AstroForecast

/// An authorized location source whose fixes and geocoding can be held until released.
@MainActor
private final class FakeLocation: LocationProviding {
    // Always, as When-In-Use doesn't exist on macOS.
    var authorization: CLAuthorizationStatus = .authorizedAlways
    var isAuthorized: Bool { authorization == .authorizedAlways }
    var coordinate = Coordinate(latitude: 51.5074, longitude: -0.1278)!
    /// nil simulates a failed reverse geocode.
    var resolvedName: String? = "London"

    var holdsFixes = false
    var holdsNames = false
    private(set) var fixCount = 0
    /// Every coordinate passed to `placeName(for:)`.
    private(set) var geocodedCoordinates: [Coordinate] = []
    private var heldFixes: [CheckedContinuation<Void, Never>] = []
    private var heldNames: [CheckedContinuation<Void, Never>] = []
    var heldFixCount: Int { heldFixes.count }
    var heldNameCount: Int { heldNames.count }

    func requestWhenInUse() {}

    func currentCoordinate() async -> Coordinate? {
        fixCount += 1
        if holdsFixes { await withCheckedContinuation { heldFixes.append($0) } }
        return coordinate
    }

    func placeName(for coordinate: Coordinate) async -> String? {
        geocodedCoordinates.append(coordinate)
        if holdsNames { await withCheckedContinuation { heldNames.append($0) } }
        return resolvedName
    }

    func releaseFixes() {
        holdsFixes = false
        heldFixes.forEach { $0.resume() }
        heldFixes.removeAll()
    }

    func releaseNames() {
        holdsNames = false
        heldNames.forEach { $0.resume() }
        heldNames.removeAll()
    }
}

@MainActor
struct AppModelTests {
    private func makeModel(reloader: FakeWidgetReloader = FakeWidgetReloader()) throws -> (AppModel, FakeLocation, Harness) {
        let h = try Harness()
        let location = FakeLocation()
        return (AppModel(
            places: h.places, location: location, forecast: h.viewModel, client: h.client,
            settings: AppSettings(
                defaults: UserDefaults(suiteName: "AppModelTests-\(UUID().uuidString)")!,
                notificationCenter: FakeNotificationCenter()
            ),
            reloader: reloader
        ), location, h)
    }

    /// The widgets reload after each refresh and whenever a place or a setting they show changes.
    @Test func widgetsReloadAfterRefreshAndPlaceAndSettingsChanges() async throws {
        let reloader = FakeWidgetReloader()
        let (model, location, h) = try makeModel(reloader: reloader)
        location.authorization = .denied
        await model.refresh()
        #expect(reloader.count == 1)

        h.places.add(h.paris)
        try await waitUntil { reloader.count == 2 }
        h.places.rename(id: h.paris.id, to: "Paname")
        try await waitUntil { reloader.count == 3 }
        model.settings.speedUnit = .knots
        try await waitUntil { reloader.count == 4 }
        model.settings.timeDisplay = .utc
        try await waitUntil { reloader.count == 5 }
        model.settings.clock = .twelveHour
        try await waitUntil { reloader.count == 6 }
        model.settings.ignoreMoonForDeepSky = true
        try await waitUntil { reloader.count == 7 }
        model.settings.selectedPlaceID = h.paris.id
        try await waitUntil { reloader.count == 8 }
        model.deletePlace(id: h.paris.id)
        try await waitUntil { reloader.count >= 8 }
    }

    /// Choosing a model fetches the place on screen from that model (a new cache), and reloads the widgets.
    @Test func weatherModelChangeRefetchesFromThatModel() async throws {
        let reloader = FakeWidgetReloader()
        let (model, location, h) = try makeModel(reloader: reloader)
        location.authorization = .denied
        h.places.add(h.paris)
        model.settings.selectedPlaceID = h.paris.id
        await model.refresh()
        let before = h.fetcher.forecastURLs.count
        #expect(h.fetcher.forecastURLs.last?.query?.contains("models=") == false)

        model.settings.weatherModel = .gfs
        await model.weatherModelChanged().value
        #expect(h.fetcher.forecastURLs.count > before)
        #expect(h.fetcher.forecastURLs.last?.query?.contains("models=gfs_seamless,best_match") == true)
        try await waitUntil { reloader.count >= 2 }
    }

    /// The app's times follow the clock setting: the model hands it to the display clock now and on every change.
    @Test func publishesTheClockSetting() async throws {
        let h = try Harness()
        h.settings.clock = .twentyFourHour
        let clock = DisplayClock(base: Locale(identifier: "en_US"))
        let model = AppModel(
            places: h.places, location: FakeLocation(), forecast: h.viewModel, client: h.client, settings: h.settings,
            reloader: FakeWidgetReloader(), clock: clock
        )
        #expect(clock.format == .twentyFourHour)
        model.settings.clock = .twelveHour
        try await waitUntil { clock.format == .twelveHour }
    }

    @Test func refreshStoresLocationAndGeocodedName() async throws {
        let (model, _, h) = try makeModel()
        await model.refresh()
        #expect(h.places.current?.name == "London")
        #expect(h.places.current?.coordinate == Coordinate(latitude: 51.51, longitude: -0.13))
        guard case .loaded = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
    }

    /// Only the ~1 km rounded coordinate goes to Apple's reverse geocoder.
    @Test func reverseGeocodingGetsTheRoundedCoordinate() async throws {
        let (model, location, _) = try makeModel()
        await model.refresh()
        #expect(location.geocodedCoordinates == [Coordinate(latitude: 51.51, longitude: -0.13)!])
    }

    @Test func failedGeocodeKeepsExistingName() async throws {
        let (model, location, h) = try makeModel()
        h.places.updateCurrentLocation(location.coordinate, name: "Home")
        location.resolvedName = nil
        await model.refresh()
        #expect(h.places.current?.name == "Home")
    }

    @Test func forecastLoadsWithoutWaitingForGeocoding() async throws {
        let (model, location, h) = try makeModel()
        location.holdsNames = true
        let refresh = Task { await model.refresh() }
        try await waitUntil {
            if case .loaded = h.viewModel.state { return true }
            return false
        }
        // Loaded while the name is still pending, under the interim coordinate name.
        #expect(location.heldNameCount == 1)
        #expect(h.places.current?.name == Formatters.coordinate(location.coordinate, format: .decimal))
        location.releaseNames()
        await refresh.value
        #expect(h.places.current?.name == "London")
    }

    @Test func overlappingRefreshesCoalesceIntoOneFollowUp() async throws {
        let (model, location, _) = try makeModel()
        location.holdsFixes = true
        let first = Task { await model.refresh() }
        try await waitUntil { location.heldFixCount == 1 }

        // Both return at once; together they request a single extra pass.
        await model.refresh()
        await model.refresh()
        #expect(location.fixCount == 1)

        location.releaseFixes()
        await first.value
        #expect(location.fixCount == 2)
    }

    @Test func deletingTheAlertPlaceFallsBackToCurrentLocation() throws {
        let (model, _, h) = try makeModel()
        h.places.add(h.london)
        h.places.add(h.paris)
        model.settings.notificationRule.placeID = h.london.id
        model.deletePlace(id: h.paris.id)
        #expect(model.settings.notificationRule.placeID == h.london.id)
        model.deletePlace(id: h.london.id)
        #expect(model.settings.notificationRule.placeID == nil)
    }

    @Test func missingAlertPlaceIsForgottenOnLoad() throws {
        let h = try Harness()
        let settings = AppSettings(
            defaults: UserDefaults(suiteName: "AppModelTests-\(UUID().uuidString)")!,
            notificationCenter: FakeNotificationCenter()
        )
        settings.notificationRule.placeID = UUID()
        let model = AppModel(
            places: h.places, location: FakeLocation(), forecast: h.viewModel, client: h.client, settings: settings
        )
        #expect(model.settings.notificationRule.placeID == nil)
    }

    @Test func forecastStartsWithTheSavedScoringOptions() throws {
        let h = try Harness()
        let settings = AppSettings(
            defaults: UserDefaults(suiteName: "AppModelTests-\(UUID().uuidString)")!,
            notificationCenter: FakeNotificationCenter()
        )
        settings.ignoreMoonForDeepSky = true
        _ = AppModel(places: h.places, location: FakeLocation(), forecast: h.viewModel, client: h.client, settings: settings)
        #expect(h.viewModel.scoringOptions == ScoringOptions(ignoreMoon: true))
    }
}
