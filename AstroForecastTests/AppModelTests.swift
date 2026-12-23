// AstroForecastTests/AppModelTests.swift
//
// Purpose:
//   Tests for the app model: the current location's fix and name, place selection, widget reloads and
//   overlapping refreshes.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import CoreLocation
import Foundation
import Testing
@testable import AstroForecast

/// An authorized location source whose fixes and geocoding can be held until released.
@MainActor
private final class FakeLocation: LocationProviding {
    // Always, as When-In-Use doesn't exist on macOS.
    /// Location access: authorized.
    var authorization: CLAuthorizationStatus = .authorizedAlways
    /// Authorized once access is granted.
    var isAuthorized: Bool { authorization == .authorizedAlways }
    /// The fix returned: London.
    var coordinate = Coordinate(latitude: 51.5074, longitude: -0.1278)!
    /// Whether requests end without a fix.
    var failsFixes = false
    /// nil simulates a failed reverse geocode.
    var resolvedName: String? = "London"

    /// Whether fixes wait until `releaseFixes()`.
    var holdsFixes = false
    /// Whether names wait until `releaseNames()`.
    var holdsNames = false
    /// Fixes asked for so far.
    private(set) var fixCount = 0
    /// Every coordinate passed to `placeName(for:)`.
    private(set) var geocodedCoordinates: [Coordinate] = []
    /// Fixes waiting.
    private var heldFixes: [CheckedContinuation<Void, Never>] = []
    /// Names waiting.
    private var heldNames: [CheckedContinuation<Void, Never>] = []
    /// How many fixes are waiting.
    var heldFixCount: Int { heldFixes.count }
    /// How many names are waiting.
    var heldNameCount: Int { heldNames.count }

    /// Does nothing.
    func requestWhenInUse() {}

    /// Counts the fix and, while holding, waits for release.
    /// - Returns: `coordinate`.
    func currentCoordinate() async -> Coordinate? {
        fixCount += 1
        if holdsFixes { await withCheckedContinuation { heldFixes.append($0) } }
        return failsFixes ? nil : coordinate
    }

    /// Records the coordinate and, while holding, waits for release.
    /// - Parameter coordinate: The coordinate.
    /// - Returns: `resolvedName`.
    func placeName(for coordinate: Coordinate) async -> String? {
        geocodedCoordinates.append(coordinate)
        if holdsNames { await withCheckedContinuation { heldNames.append($0) } }
        return resolvedName
    }

    /// Stops holding fixes and lets the waiting ones go on.
    func releaseFixes() {
        holdsFixes = false
        heldFixes.forEach { $0.resume() }
        heldFixes.removeAll()
    }

    /// Stops holding names and lets the waiting ones go on.
    func releaseNames() {
        holdsNames = false
        heldNames.forEach { $0.resume() }
        heldNames.removeAll()
    }
}

/// Tests for App Model.
@MainActor
struct AppModelTests {
    /// An app model on a harness with the fake location.
    /// - Parameter reloader: The widget reloader; a new fake by default.
    /// - Returns: The model, its location source and the harness.
    /// - Throws: An error from building the harness.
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

    /// A refresh gives the current location its Bortle class from the lookup.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func refreshLooksUpTheCurrentLocationsBortleClass() async throws {
        let h = try Harness()
        let settings = AppSettings(
            defaults: UserDefaults(suiteName: "AppModelTests-\(UUID().uuidString)")!,
            notificationCenter: FakeNotificationCenter()
        )
        let model = AppModel(
            places: h.places, location: FakeLocation(), forecast: h.viewModel, client: h.client, settings: settings,
            reloader: FakeWidgetReloader(),
            autoBortle: AutoBortle(places: h.places, settings: settings) { _ in 7 }
        )
        await model.refresh()
        #expect(h.places.current?.bortle == 7)
        #expect(h.places.current?.bortleIsAutomatic == true)
    }

    /// A refresh also gives saved places that have no class one, even when location isn't authorized.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func refreshLooksUpSavedPlacesWithoutAClass() async throws {
        let h = try Harness()
        let settings = AppSettings(
            defaults: UserDefaults(suiteName: "AppModelTests-\(UUID().uuidString)")!,
            notificationCenter: FakeNotificationCenter()
        )
        let location = FakeLocation()
        location.authorization = .denied
        let kielder = Place(name: "Kielder", coordinate: Coordinate(latitude: 55.23, longitude: -2.58)!)
        let rome = Place(name: "Rome", coordinate: Coordinate(latitude: 41.9, longitude: 12.5)!, bortle: 4)
        h.places.add(kielder)
        h.places.add(rome)
        let model = AppModel(
            places: h.places, location: location, forecast: h.viewModel, client: h.client, settings: settings,
            reloader: FakeWidgetReloader(),
            autoBortle: AutoBortle(places: h.places, settings: settings) { _ in 3 }
        )
        await model.refresh()
        #expect(h.places.saved[0].bortle == 3)
        #expect(h.places.saved[0].bortleIsAutomatic)
        #expect(h.places.saved[1].bortle == 4)
        #expect(!h.places.saved[1].bortleIsAutomatic)
    }

    /// The widgets reload after each refresh and whenever a place or a setting they show changes.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// Test: Refresh stores location and geocoded name.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func reverseGeocodingGetsTheRoundedCoordinate() async throws {
        let (model, location, _) = try makeModel()
        await model.refresh()
        #expect(location.geocodedCoordinates == [Coordinate(latitude: 51.51, longitude: -0.13)!])
    }

    /// Test: Failed geocode keeps existing name.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func failedGeocodeKeepsExistingName() async throws {
        let (model, location, h) = try makeModel()
        h.places.updateCurrentLocation(location.coordinate, name: "Home")
        location.resolvedName = nil
        await model.refresh()
        #expect(h.places.current?.name == "Home")
    }

    /// Test: Forecast loads without waiting for geocoding.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// Test: Overlapping refreshes coalesce into one follow up.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    // MARK: Location access

    /// Allowing location never shows the refused-location screen or "Add a place": progress until the first fix.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func allowingLocationGoesStraightToTheForecast() async throws {
        let (model, location, h) = try makeModel()
        location.authorization = .notDetermined
        #expect(model.isSettlingLocation)
        await model.refresh()
        #expect(h.viewModel.state == .noPlace)
        #expect(model.isSettlingLocation)

        location.authorization = .authorizedAlways
        model.checkLocationAccess(justAnswered: true)
        #expect(!model.isShowingLocationNotice)
        #expect(model.isSettlingLocation)
        await model.refresh()
        #expect(h.places.saved.isEmpty)
        #expect(h.viewModel.selectedPlace?.isCurrentLocation == true)
    }

    /// Location is allowed but there is no fix: "Add a place" shows after all, rather than progress for ever.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func allowedLocationWithoutAFixStopsSettling() async throws {
        let (model, location, h) = try makeModel()
        location.failsFixes = true
        await model.refresh()
        #expect(!model.isSettlingLocation)
        #expect(!model.isShowingLocationNotice)
        #expect(h.places.saved.isEmpty)
    }

    /// Refusing location with no places shows the explanation; Continue closes it, adds Rome and loads its forecast.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func refusingLocationWithoutPlacesAddsRomeOnContinue() async throws {
        let (model, location, h) = try makeModel()
        location.authorization = .denied
        model.checkLocationAccess(justAnswered: true)
        #expect(model.isShowingLocationNotice)
        #expect(h.places.saved.isEmpty)

        let load = try #require(model.continueWithoutLocation())
        #expect(!model.isShowingLocationNotice)
        #expect(h.places.saved.map(\.coordinate) == [Coordinate(latitude: 41.89, longitude: 12.51)!])
        await load.value
        #expect(h.viewModel.selectedPlace?.id == h.places.saved.first?.id)
        guard case .loaded = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }

        // The next launch goes straight in.
        model.checkLocationAccess()
        #expect(!model.isShowingLocationNotice)
    }

    /// Refusing location with places saved explains once and adds nothing.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func refusingLocationWithPlacesAddsNothing() throws {
        let (model, location, h) = try makeModel()
        h.places.add(h.paris)
        location.authorization = .denied
        model.checkLocationAccess()
        #expect(!model.isShowingLocationNotice)  // refused before this launch: nothing new to say

        model.checkLocationAccess(justAnswered: true)
        #expect(model.isShowingLocationNotice)
        #expect(model.continueWithoutLocation() == nil)
        #expect(h.places.saved.map(\.id) == [h.paris.id])

        model.checkLocationAccess(justAnswered: true)
        #expect(!model.isShowingLocationNotice)
    }

    /// Deleting the last place with location refused brings the explanation back once the places list closes.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func deletingTheLastPlaceWithoutLocationExplainsAgain() throws {
        let (model, location, h) = try makeModel()
        h.places.add(h.paris)
        location.authorization = .denied
        model.isShowingPlaces = true
        model.deletePlace(id: h.paris.id)
        model.isShowingPlaces = false
        model.placesSheetDismissed()
        #expect(model.isShowingLocationNotice)

        // Turning location on in system settings takes it down.
        location.authorization = .authorizedAlways
        model.checkLocationAccess()
        #expect(!model.isShowingLocationNotice)
    }

    /// Test: Deleting the alert place falls back to current location.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// Test: Missing alert place is forgotten on load.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// Test: Forecast starts with the saved scoring options.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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
