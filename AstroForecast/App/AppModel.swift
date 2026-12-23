// AstroForecast/App/AppModel.swift
//
// Purpose:
//   The app model: builds and owns the long-lived objects (places, location, forecast, settings, log),
//   reacts to setting changes, refreshes, opens widget links and runs tonight's alert check.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import CoreLocation
import Foundation
import Observation
import OSLog

/// Builds and owns the app's long-lived objects.
@MainActor @Observable
final class AppModel {
    /// The places.
    let places: PlaceStore
    /// Location services.
    let location: any LocationProviding
    /// The forecast screen's view model.
    let forecast: ForecastViewModel
    /// The Open-Meteo client.
    let client: OpenMeteoClient
    /// The settings.
    let settings: AppSettings
    /// Looks up places' Bortle classes; nil in tests and anywhere lookups aren't wanted.
    let autoBortle: AutoBortle?
    /// The observing log.
    let log: ObservingLogStore
    /// Reloads the widgets.
    @ObservationIgnored private let reloader: any WidgetReloading
    /// Where the app's views read the clock setting from (`Formatters`' default).
    @ObservationIgnored private let displayClock: DisplayClock

    /// Wires the model together.
    /// - Parameters:
    ///   - places: The places.
    ///   - location: Location services.
    ///   - forecast: The forecast view model.
    ///   - client: The Open-Meteo client.
    ///   - settings: The settings.
    ///   - reloader: Reloads the widgets; WidgetKit by default.
    ///   - clock: The shared display clock; the app's by default.
    ///   - log: The observing log; an in-memory one by default.
    ///   - autoBortle: Looks up Bortle classes; none by default.
    init(
        places: PlaceStore, location: any LocationProviding, forecast: ForecastViewModel, client: OpenMeteoClient,
        settings: AppSettings, reloader: any WidgetReloading = WidgetCenterReloader(), clock: DisplayClock = .shared,
        log: ObservingLogStore? = nil, autoBortle: AutoBortle? = nil
    ) {
        self.autoBortle = autoBortle
        self.log = log ?? ObservingLogStore(fileURL: nil, cloud: nil)
        displayClock = clock
        clock.format = settings.clock
        self.client = client
        self.settings = settings
        self.places = places
        self.location = location
        self.forecast = forecast
        self.reloader = reloader
        forecast.scoringOptions = settings.scoringOptions
        forecast.weatherModel = settings.weatherModel
        forgetMissingAlertPlace()
        reloadWidgetsOnChange()
        observeAutoBortleSetting()
    }

    /// Looks every place up again whenever "Set Bortle class automatically" is turned on. Observation fires once per
    /// registration, so each change registers again.
    private func observeAutoBortleSetting() {
        guard autoBortle != nil else { return }
        withObservationTracking {
            _ = settings.autoBortle
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.settings.autoBortle { await self.autoBortle?.updateAll() }
                self.observeAutoBortleSetting()
            }
        }
    }

    /// Reloads the widgets whenever a place or a setting they show changes, however it was changed
    /// (a Settings binding, the places list or a refresh). Observation fires once per registration,
    /// so each change registers again.
    private func reloadWidgetsOnChange() {
        withObservationTracking {
            _ = places.saved
            _ = places.current
            _ = settings.speedUnit
            _ = settings.temperatureUnit
            _ = settings.timeDisplay
            _ = settings.clock
            _ = settings.weatherModel
            _ = settings.ignoreMoonForDeepSky
            _ = settings.nightRating
            _ = settings.selectedPlaceID
        } onChange: { [weak self] in
            // Runs before the change lands; reload and observe again once it has.
            Task { @MainActor in
                guard let self else { return }
                self.displayClock.format = self.settings.clock
                self.forecast.placesChanged()
                self.reloader.reloadAll()
                #if os(iOS)
                self.sendToWatch()
                #endif
                self.reloadWidgetsOnChange()
            }
        }
    }

    #if os(iOS)
    /// Sends the watch its snapshot, once started.
    @ObservationIgnored private var watchSync: WatchSync?

    /// Starts sending places and settings to the watch: now, and on every change the widgets also follow.
    /// - Parameter sync: The watch sync.
    func startWatchSync(_ sync: WatchSync) {
        watchSync = sync
        sendToWatch()
    }

    /// Sends the watch the current snapshot.
    private func sendToWatch() {
        watchSync?.update(watchSnapshot())
    }
    #endif

    /// The app's real dependencies: files and settings in the App Group (shared with the widgets),
    /// CoreLocation and Open-Meteo.
    convenience init() {
        let storage = Self.storage()
        let places = PlaceStore(fileURL: storage.support.appendingPathComponent(SharedStorageMigration.placesFileName))
        let client = OpenMeteoClient(
            fetcher: URLSessionFetcher(),
            cache: ForecastCache(directory: AppGroup.forecastCacheDirectory(in: storage.caches))
        )
        let settings = AppSettings(defaults: storage.defaults)
        // The log is the app's own (the widgets don't read it) and syncs through iCloud's key-value store.
        let cloud = NSUbiquitousKeyValueStore.default
        let log = ObservingLogStore(
            fileURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("observing-log.json"),
            cloud: cloud
        )
        log.observeCloud(cloud)
        // The key is empty in builds without LightPollution.local.xcconfig, which skips the lookups.
        let key = Bundle.main.object(forInfoDictionaryKey: "LightPollutionAPIKey") as? String
        let lightPollution = LightPollutionClient(apiKey: key?.isEmpty == false ? key : nil)
        self.init(
            places: places, location: LocationProvider(),
            forecast: ForecastViewModel(client: client, places: places, settings: settings, prefetchesOtherPlaces: true),
            client: client,
            settings: settings, log: log,
            autoBortle: AutoBortle(places: places, settings: settings) { try await lightPollution.bortle(at: $0) }
        )
    }

    /// Where places, the forecast cache and settings live. The App Group container, after copying the
    /// app's own places and settings into it once. Without the group (e.g. an unsigned test host), or
    /// while that copy has not succeeded, the app's own Application Support, Caches and standard
    /// defaults, so nothing is lost and the copy is retried on the next launch.
    /// - Parameter fileManager: The file manager; the default one by default.
    /// - Returns: The support and caches folders and the defaults to use.
    private static func storage(
        fileManager: FileManager = .default
    ) -> (support: URL, caches: URL, defaults: UserDefaults) {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let local = (support: support, caches: caches, defaults: UserDefaults.standard)
        guard let group = AppGroup.containerURL(fileManager: fileManager), let groupDefaults = AppGroup.defaults()
        else { return local }

        let groupSupport = AppGroup.supportDirectory(in: group)
        let migration = SharedStorageMigration(
            oldDefaults: .standard, newDefaults: groupDefaults, oldSupport: support, newSupport: groupSupport,
            fileManager: fileManager
        )
        migration.runIfNeeded()
        guard migration.hasRun else { return local }
        return (groupSupport, AppGroup.cachesDirectory(in: group), groupDefaults)
    }

    /// Deletes a saved place. An evening alert set for it falls back to the current location.
    /// - Parameter id: The place's id.
    func deletePlace(id: UUID) {
        places.delete(id: id)
        forgetMissingAlertPlace()
    }

    /// Points the alert at the current location when its saved place no longer exists.
    private func forgetMissingAlertPlace() {
        guard let id = settings.notificationRule.placeID, !places.saved.contains(where: { $0.id == id }) else { return }
        settings.notificationRule.placeID = nil
    }

    #if os(iOS)
    /// The check started by the latest rule change.
    @ObservationIgnored private var alertCheckTask: Task<Void, Never>?

    /// Call after the user turns the evening alert on or off or edits it. Asks for the next background
    /// check, then runs tonight's check now, so a rule set shortly before its time (e.g. at 15:30 for
    /// 16:00) still alerts tonight. The stale-alert guard and the sent-key dedupe apply as in the
    /// background. Each call cancels the previous call's check and waits for it to end, so only the
    /// latest rule can schedule an alert. Returns the new check, for tests to await.
    /// - Parameter now: The current time; now by default.
    /// - Returns: The check.
    @discardableResult
    func alertRuleChanged(now: Date = .now) -> Task<Void, Never> {
        BackgroundRefresh.scheduleNext(rule: settings.notificationRule, now: now)
        let previous = alertCheckTask
        previous?.cancel()
        let task = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            do {
                try await BackgroundRefresh.check(appModel: self, center: settings.notificationCenter, now: now)
            } catch is CancellationError {
                // A newer rule change took over.
            } catch {
                Logger(subsystem: "org.davemercer.astroforecast", category: "AppModel")
                    .error("Tonight's check failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        alertCheckTask = task
        return task
    }

    /// Call after the user changes how hours are scored (ignoring the Moon). Rebuilds the forecast on
    /// screen from the loaded data, without a fetch, then re-runs tonight's check as a rule edit does,
    /// since tonight's deep-sky score may have changed. Returns the check, for tests to await.
    /// - Parameter now: The current time; now by default.
    /// - Returns: The check.
    @discardableResult
    func scoringOptionsChanged(now: Date = .now) -> Task<Void, Never> {
        forecast.scoringOptions = settings.scoringOptions
        return alertRuleChanged(now: now)
    }
    #else
    /// Call after the user changes how hours are scored (ignoring the Moon). Rebuilds the forecast on
    /// screen from the loaded data, without a fetch. The Mac has no evening alert to re-check.
    func scoringOptionsChanged() {
        forecast.scoringOptions = settings.scoringOptions
    }
    #endif

    /// Call after the user picks a weather model: fetches the place on screen from it (each model has its own
    /// cache) and, on iPhone and iPad, re-runs tonight's check, whose scores may have changed. Returns the work,
    /// for tests to await.
    /// - Parameter now: The current time; now by default.
    /// - Returns: The reload (and check).
    @discardableResult
    func weatherModelChanged(now: Date = .now) -> Task<Void, Never> {
        forecast.weatherModel = settings.weatherModel
        let forecast = self.forecast
        #if os(iOS)
        let check = alertRuleChanged(now: now)
        return Task {
            await forecast.load()
            await check.value
        }
        #else
        return Task { await forecast.load() }
        #endif
    }

    /// Opens the night a widget link points at: selects its place and loads it; the forecast view model
    /// then selects the night when that load finishes (the sidebar's selection on iPad, a push on
    /// iPhone), even if a refresh cancels this load first. An unknown place is ignored. If no loaded
    /// night matches, the place is shown with its default night.
    /// - Parameter link: The widget link.
    func open(_ link: NightLink) async {
        guard ([places.current].compactMap { $0 } + places.saved).contains(where: { $0.id == link.placeID }) else { return }
        forecast.selectedPlaceID = link.placeID
        forecast.pushedNightID = nil
        forecast.pendingNightLink = link
        await forecast.load()
    }

    /// Whether the add-place sheet is up. Kept here so the Mac's File > New Place… command can show it.
    var isAddingPlace = false
    /// Whether the places list sheet is up. The same view presents both sheets, and only one at a time.
    var isShowingPlaces = false
    /// Set when New Place was asked for while the places sheet was up: add-place follows once it has gone.
    @ObservationIgnored private var addsPlaceAfterPlaces = false

    /// File > New Place… (⌘N) and the place menu's "Add a place": shows the add-place sheet. If the
    /// places sheet is up, closes it first; `placesSheetDismissed()` then shows add-place.
    func requestNewPlace() {
        if isShowingPlaces {
            addsPlaceAfterPlaces = true
            isShowingPlaces = false
        } else {
            isAddingPlace = true
        }
    }

    /// Call when the places sheet has gone, by any route.
    func placesSheetDismissed() {
        guard addsPlaceAfterPlaces else {
            // The last place may have been deleted.
            checkLocationAccess()
            return
        }
        addsPlaceAfterPlaces = false
        isAddingPlace = true
    }

    // MARK: Location access

    /// Whether the screen explaining that location access was refused is up.
    private(set) var isShowingLocationNotice = false
    /// Set once an allowed location request has ended without a fix.
    private var hasFailedToLocate = false

    /// Whether there is any place to forecast: the current location or a saved one.
    var hasPlaces: Bool { places.current != nil || !places.saved.isEmpty }

    /// Whether the user, or a restriction on the device, refuses location access.
    private var isLocationRefused: Bool {
        location.authorization == .denied || location.authorization == .restricted
    }

    /// True while having no place is only temporary: the permission prompt is up, the first fix is on its way, or
    /// the refused-location screen is about to add one. The forecast screen then shows progress, not "Add a place".
    var isSettlingLocation: Bool {
        location.authorization == .notDetermined || isShowingLocationNotice || (location.isAuthorized && !hasFailedToLocate)
    }

    /// Call on launch, when the location permission changes and when a places sheet closes. With location refused,
    /// shows the explanation if there are no places, or if the user has just refused and hasn't read it before.
    /// With location allowed, takes it down again.
    /// - Parameter justAnswered: True when the permission prompt was just answered; false by default.
    func checkLocationAccess(justAnswered: Bool = false) {
        guard isLocationRefused else {
            isShowingLocationNotice = false
            return
        }
        if !hasPlaces || (justAnswered && !settings.hasSeenLocationNotice) {
            isShowingLocationNotice = true
        }
    }

    /// The refused-location screen's Continue button: closes it and, when there are no places, adds Rome.
    /// - Returns: The refresh that loads Rome's forecast, for tests to await, or nil when nothing was added.
    @discardableResult
    func continueWithoutLocation() -> Task<Void, Never>? {
        isShowingLocationNotice = false
        settings.hasSeenLocationNotice = true
        guard isLocationRefused, !hasPlaces else { return nil }
        places.add(Self.defaultPlace())
        return Task { await refresh() }
    }

    /// The place added when location is refused and there are no places: Rome (GeoNames' coordinates, rounded to about
    /// 1 km), named in the app's language.
    /// - Returns: The place, with a new id.
    private static func defaultPlace() -> Place {
        Place(
            name: String(localized: "Rome, Italy", comment: "Name of the place added when location access was refused"),
            coordinate: Coordinate(latitude: 41.89, longitude: 12.51)!
        )
    }

    /// The manual refresh: View > Refresh (⌘R) and the refresh button on the Mac and iPad, pull to
    /// refresh on iPhone. Reloads the selected place, fetching unless the forecast was fetched in the
    /// last 10 minutes (`OpenMeteoClient`'s manual-refresh throttle).
    func refreshNow() async {
        await forecast.load(forceRefresh: true)
        // The shared forecast cache may be newer now.
        reloader.reloadAll()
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
        // The shared forecast cache may be newer now.
        reloader.reloadAll()
    }

    /// One refresh: locates (when allowed), updates the current location and its name, and reloads the forecast.
    private func refreshOnce() async {
        guard location.isAuthorized, let coordinate = await location.currentCoordinate() else {
            if location.isAuthorized { hasFailedToLocate = true }
            // Saved places still get their Bortle class (those saved before the setting existed, say).
            async let bortle: Void = lookUpBortleClasses()
            await forecast.load()
            await bortle
            return
        }
        // Store the new coordinate under the existing name, so the forecast loads without
        // waiting for reverse geocoding; the name follows when it resolves.
        let interimName = places.current?.name ?? Formatters.coordinate(coordinate, format: settings.coordinateFormat)
        places.updateCurrentLocation(coordinate, name: interimName)
        // Apple's reverse geocoder gets the same ~1 km precision as Open-Meteo, never the exact fix.
        async let resolvedName = location.placeName(for: coordinate.rounded(toPlaces: 2))
        async let bortle: Void = lookUpBortleClasses()
        await forecast.load()
        await bortle
        // A failed lookup keeps the existing name rather than replacing it with coordinates.
        if let name = await resolvedName {
            places.updateCurrentLocation(coordinate, name: name)
        }
    }

    /// Looks up the Bortle class of every place that needs one: the current location and the saved places.
    private func lookUpBortleClasses() async {
        await autoBortle?.updateAll()
    }
}
