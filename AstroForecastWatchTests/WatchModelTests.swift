// AstroForecastWatchTests/WatchModelTests.swift
//
// Purpose:
//   Tests for the watch app: the snapshot store, the forecast model, complication reloads,
//   complication content and the WatchConnectivity receiver.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
import WatchConnectivity
@testable import AstroForecastWatch

/// Always fails, as when the watch is offline.
private struct OfflineFetcher: HTTPFetching {
    /// - Parameter url: The request.
    /// - Returns: Never returns.
    /// - Throws: `URLError(.notConnectedToInternet)`, always.
    func data(from url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }
}

/// Counts complication reloads and recommendation invalidations.
private final class ReloadCounter: @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// The count.
    private var count = 0
    /// Recommendation invalidations so far.
    private var invalidations = 0
    /// The count so far.
    var value: Int { lock.withLock { count } }
    /// Recommendation invalidations so far.
    var recommendations: Int { lock.withLock { invalidations } }
    /// A reloader that counts into this counter.
    var reloader: ComplicationReloader {
        ComplicationReloader(
            reloadTimelines: { self.lock.withLock { self.count += 1 } },
            invalidateRecommendations: { self.lock.withLock { self.invalidations += 1 } }
        )
    }
}

/// - Returns: A new, empty temp directory.
/// - Throws: A file-system error.
private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Counts fetches.
private final class FetchCounter: @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// The count.
    private var count = 0
    /// The count so far.
    var value: Int { lock.withLock { count } }
    /// Adds one.
    func increment() { lock.withLock { count += 1 } }
}

/// Serves the sample London forecast, fetched at `WatchSample.now`.
/// - Returns: The fetch.
/// - Throws: An error when the sample isn't bundled.
private func sampleFetch() throws -> @Sendable (Coordinate) async throws -> ForecastResult {
    let bundle = try #require(WatchSample.bundle())
    return { _ in ForecastResult(bundle: bundle, servedFromCacheAfterError: false) }
}

/// Tests for Watch Model.
@MainActor
struct WatchModelTests {
    /// Tonight's sky comes with the forecast, for the place shown: the same as the phone's "What's up".
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func forecastCarriesTonightsSky() async throws {
        let content = await WatchForecastModel.makeContent(snapshot: WatchSample.snapshot, fetch: try sampleFetch(),
                                                           now: WatchSample.now)
        guard case let .forecast(forecast) = content else {
            Issue.record("no forecast")
            return
        }
        let place = try #require(WatchForecastModel.place(for: WatchSample.snapshot))
        #expect(forecast.sky == SkyTonight.compute(window: forecast.summary.night.window, coordinate: place.coordinate))
        #expect(!forecast.sky.planets.isEmpty || !forecast.sky.showers.isEmpty)
    }

    /// Test: No snapshot shows set up.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func noSnapshotShowsSetUp() async throws {
        let fetch = try sampleFetch()
        let none = await WatchForecastModel.makeContent(snapshot: nil, fetch: fetch, now: WatchSample.now)
        #expect(none == .setUp)
        // A snapshot without places shows the same message.
        let empty = await WatchForecastModel.makeContent(snapshot: WatchSnapshot(), fetch: fetch, now: WatchSample.now)
        #expect(empty == .setUp)

        let model = WatchForecastModel(fetch: fetch, now: { WatchSample.now })
        await model.refresh(snapshot: nil)
        #expect(model.content == .setUp)
    }

    /// Test: Concurrent refreshes fetch once.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func concurrentRefreshesFetchOnce() async throws {
        let bundle = try #require(WatchSample.bundle())
        let count = FetchCounter()
        let model = WatchForecastModel(
            fetch: { _ in
                count.increment()
                try await Task.sleep(for: .milliseconds(200))
                return ForecastResult(bundle: bundle, servedFromCacheAfterError: false)
            },
            now: { WatchSample.now }
        )
        // As at launch: the first appearance and the scene becoming active, for the same snapshot.
        async let first: Void = model.refresh(snapshot: WatchSample.snapshot)
        async let second: Void = model.refresh(snapshot: WatchSample.snapshot)
        _ = await (first, second)
        #expect(count.value == 1)
        guard case .forecast = model.content else {
            Issue.record("Expected a forecast, got \(model.content)")
            return
        }
        // Once done, a later refresh loads again (through the cache, in the app).
        await model.refresh(snapshot: WatchSample.snapshot)
        #expect(count.value == 2)
    }

    /// Test: Deleted selection falls back.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func deletedSelectionFallsBack() async throws {
        let paris = Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!)
        let london = WatchSample.london
        // The selection was deleted on the phone: as on the phone and in the widget, the current
        // location is shown, or without one the first saved place.
        let withCurrent = WatchSnapshot(current: london, saved: [paris], selectedPlaceID: UUID())
        #expect(WatchForecastModel.place(for: withCurrent) == london)
        let savedOnly = WatchSnapshot(saved: [paris, london], selectedPlaceID: UUID())
        #expect(WatchForecastModel.place(for: savedOnly) == paris)
        let selected = WatchSnapshot(current: london, saved: [paris], selectedPlaceID: paris.id)
        #expect(WatchForecastModel.place(for: selected) == paris)

        let content = await WatchForecastModel.makeContent(snapshot: savedOnly, fetch: try sampleFetch(), now: WatchSample.now)
        guard case let .forecast(forecast) = content else {
            Issue.record("Expected a forecast, got \(content)")
            return
        }
        #expect(forecast.summary.placeName == "Paris")
    }

    /// Test: Stale after six hours when fetch fails.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func staleAfterSixHoursWhenFetchFails() async throws {
        let sample = try #require(WatchSample.bundle())
        let snapshot = WatchSample.snapshot
        let coordinate = WatchSample.london.coordinate

        /// The watch's content when the fetch fails.
        /// - Parameter hours: The cached forecast's age in hours, or nil for no cache.
        /// - Returns: The content.
        /// - Throws: An error when the cache can't be written.
        func content(cachedHoursAgo hours: Double?) async throws -> WatchContent {
            let cache = ForecastCache(directory: try temporaryDirectory())
            if let hours {
                let fetchedAt = WatchSample.now.addingTimeInterval(-hours * 3600)
                try cache.save(ForecastBundle(weather: sample.weather, aerosol: sample.aerosol, fetchedAt: fetchedAt), for: coordinate)
            }
            let client = OpenMeteoClient(fetcher: OfflineFetcher(), cache: cache, now: { WatchSample.now })
            return await WatchForecastModel.makeContent(
                snapshot: snapshot, fetch: { try await client.forecast(for: $0, forceRefresh: false) }, now: WatchSample.now
            )
        }

        guard case let .forecast(recent) = try await content(cachedHoursAgo: 5) else {
            Issue.record("Expected the cached forecast")
            return
        }
        #expect(!recent.summary.isStale)
        guard case let .forecast(old) = try await content(cachedHoursAgo: 7) else {
            Issue.record("Expected the cached forecast")
            return
        }
        #expect(old.summary.isStale)
        // Nothing cached: "Can't update".
        #expect(try await content(cachedHoursAgo: nil) == .unavailable)
    }

    /// Test: Snapshot persists across launch.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func snapshotPersistsAcrossLaunch() async throws {
        let file = try temporaryDirectory().appendingPathComponent(WatchGroup.snapshotFileName)
        let store = WatchStore(fileURL: file)
        #expect(store.snapshot == nil)
        let snapshot = WatchSnapshot(current: WatchSample.london, temperatureUnitKey: "F", speedUnitKey: "kn", timeDisplayUTC: true)
        store.receive(context: try snapshot.encoded())
        #expect(store.snapshot == snapshot)

        // The next launch reads it back before any context arrives.
        #expect(WatchStore(fileURL: file).snapshot == snapshot)
        // An unreadable context leaves the snapshot alone.
        store.receive(context: ["other": 1])
        #expect(WatchStore(fileURL: file).snapshot == snapshot)
    }

    /// Test: Units follow snapshot.
    @Test func unitsFollowSnapshot() {
        let uk = Locale(identifier: "en_GB")
        let chosen = WatchDisplay(
            snapshot: WatchSnapshot(temperatureUnitKey: "F", speedUnitKey: "kn", timeDisplayUTC: true), locale: uk
        )
        #expect(chosen.temperatureUnit == .fahrenheit)
        #expect(chosen.speedUnit == .knots)
        #expect(chosen.timeDisplay == .utc)
        #expect(chosen.timeZone(for: TimeZone(identifier: "Europe/London")!) == .gmt)

        // Automatic (nil keys) follows the watch's region, as on the phone.
        let automatic = WatchDisplay(snapshot: WatchSnapshot(), locale: uk)
        #expect(automatic.temperatureUnit == .celsius)
        #expect(automatic.speedUnit == .milesPerHour)
        #expect(automatic.timeDisplay == .local)
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        #expect(automatic.timeZone(for: tokyo) == tokyo)
        let us = WatchDisplay(snapshot: nil, locale: Locale(identifier: "en_US"))
        #expect(us.temperatureUnit == .fahrenheit)
        #expect(us.speedUnit == .milesPerHour)
        #expect(us.clock == nil)
        #expect(WatchDisplay(snapshot: WatchSnapshot(clockKey: "twentyFourHour")).clock == .twentyFourHour)
        #expect(WatchDisplay(snapshot: WatchSnapshot(clockKey: "sundial")).clock == nil)
        #expect(us.weatherModel == .bestMatch)
        #expect(WatchDisplay(snapshot: WatchSnapshot(weatherModelKey: "icon_seamless")).weatherModel == .icon)
    }

    // MARK: Complications

    /// The complications show what the app's Tonight shows for "Same as app", or the chosen saved place,
    /// scored with the snapshot's settings.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func complicationContentFromWatchSnapshot() async throws {
        let fetch = try sampleFetch()
        let paris = Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!)
        let snapshot = WatchSnapshot(current: WatchSample.london, saved: [paris], selectedPlaceID: WatchSample.london.id)

        // Before the iPhone has sent anything, and with no places.
        #expect(await TonightEntryContent.makeContent(snapshot: nil, choice: .sameAsApp, fetch: fetch, now: WatchSample.now) == .setUp)
        #expect(await TonightEntryContent.makeContent(snapshot: WatchSnapshot(), choice: .sameAsApp, fetch: fetch, now: WatchSample.now) == .chooseAPlace)

        // "Same as app": the app's place and tonight.
        let app = await WatchForecastModel.makeContent(snapshot: snapshot, fetch: fetch, now: WatchSample.now)
        let sameAsApp = await TonightEntryContent.makeContent(snapshot: snapshot, choice: .sameAsApp, fetch: fetch, now: WatchSample.now)
        guard case let .forecast(forecast) = app, case let .summary(summary) = sameAsApp else {
            Issue.record("Expected forecasts, got \(app) and \(sameAsApp)")
            return
        }
        #expect(summary == forecast.summary)
        #expect(summary.placeName == "London")

        // A saved place; one deleted on the phone falls back to the app's place.
        let saved = await TonightEntryContent.makeContent(snapshot: snapshot, choice: .saved(paris.id), fetch: fetch, now: WatchSample.now)
        guard case let .summary(parisSummary) = saved else {
            Issue.record("Expected a summary, got \(saved)")
            return
        }
        #expect(parisSummary.placeName == "Paris")
        let deleted = await TonightEntryContent.makeContent(snapshot: snapshot, choice: .saved(UUID()), fetch: fetch, now: WatchSample.now)
        #expect(deleted == sameAsApp)

        // The snapshot's moon setting scores the deep sky, as in the app.
        var ignoringMoon = snapshot
        ignoringMoon.ignoreMoonForDeepSky = true
        let appIgnoring = await WatchForecastModel.makeContent(snapshot: ignoringMoon, fetch: fetch, now: WatchSample.now)
        let ignoring = await TonightEntryContent.makeContent(snapshot: ignoringMoon, choice: .sameAsApp, fetch: fetch, now: WatchSample.now)
        guard case let .forecast(appForecast) = appIgnoring else {
            Issue.record("Expected a forecast, got \(appIgnoring)")
            return
        }
        #expect(ignoring == .summary(appForecast.summary))
    }

    /// Test: Snapshot arrival reloads complications.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func snapshotArrivalReloadsComplications() throws {
        let reloads = ReloadCounter()
        let store = WatchStore(fileURL: nil, complications: reloads.reloader)
        store.apply(WatchSample.snapshot)
        #expect(reloads.value == 1)
        // The faces' place choices are re-read too: the saved places may have changed.
        #expect(reloads.recommendations == 1)
        // The same snapshot again changes nothing.
        store.receive(context: try WatchSample.snapshot.encoded())
        #expect(reloads.value == 1)
        #expect(reloads.recommendations == 1)
        var changed = WatchSample.snapshot
        changed.saved = [Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!)]
        store.apply(changed)
        #expect(reloads.value == 2)
        #expect(reloads.recommendations == 2)
    }

    /// Test: Forecast load reloads complications.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func forecastLoadReloadsComplications() async throws {
        let reloads = ReloadCounter()
        let model = WatchForecastModel(fetch: try sampleFetch(), now: { WatchSample.now }, complications: reloads.reloader)
        await model.refresh(snapshot: nil)
        #expect(reloads.value == 0)
        await model.refresh(snapshot: WatchSample.snapshot)
        #expect(reloads.value == 1)
        // A forecast doesn't change the place choices.
        #expect(reloads.recommendations == 0)
        // The same forecast again (from the cache) leaves the complications alone.
        await model.refresh(snapshot: WatchSample.snapshot)
        #expect(reloads.value == 1)
    }
}

/// A `WCSession` stand-in for the receiver: the test sets its state.
private final class FakeReceivingSession: WatchReceivingSession, @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// The session's activation state.
    private var state: WCSessionActivationState = .notActivated
    /// Whether content is pending.
    private var pending = true
    /// The session's activation state.
    var activationState: WCSessionActivationState {
        get { lock.withLock { state } }
        set { lock.withLock { state = newValue } }
    }
    /// Whether content is pending.
    var hasContentPending: Bool {
        get { lock.withLock { pending } }
        set { lock.withLock { pending = newValue } }
    }
}

/// A flag set when a wait finishes.
private final class Finished: @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// Whether the flag is set.
    private var value = false
    /// Whether the flag is set.
    var isSet: Bool { lock.withLock { value } }
    /// Sets the flag.
    func set() { lock.withLock { value = true } }
}

/// Tests for Watch Session Receiver.
@MainActor
struct WatchSessionReceiverTests {
    /// The sample snapshot with Paris saved.
    private let paris: WatchSnapshot = {
        var snapshot = WatchSample.snapshot
        snapshot.saved = [Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!)]
        return snapshot
    }()

    /// Contexts delivered one after another on WCSession's queue are applied in that order.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func appliesSnapshotsInOrder() async throws {
        let store = WatchStore(fileURL: nil)
        let session = FakeReceivingSession()
        session.activationState = .activated
        session.hasContentPending = false
        let receiver = WatchSessionReceiver(store: store, session: session)
        let first = try WatchSample.snapshot.encoded()
        let second = try paris.encoded()
        await Task.detached {
            for _ in 0..<50 {
                receiver.deliver(first)
                receiver.deliver(second)
            }
        }.value
        await receiver.finishDeliveries()
        #expect(store.snapshot == paris)
    }

    /// The WatchConnectivity background task: it waits for activation and for the pending content, and
    /// returns only once the snapshot is applied, saved and the complications reloaded.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func backgroundTaskWaitsUntilSnapshotApplied() async throws {
        let reloads = ReloadCounter()
        let file = try temporaryDirectory().appendingPathComponent("snapshot.json")
        let store = WatchStore(fileURL: file, complications: reloads.reloader)
        let session = FakeReceivingSession()
        let receiver = WatchSessionReceiver(store: store, session: session)

        let finished = Finished()
        let task = Task.detached {
            await receiver.finishDeliveries(pollInterval: .milliseconds(5))
            finished.set()
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(!finished.isSet)  // not activated yet

        session.activationState = .activated
        try await Task.sleep(for: .milliseconds(50))
        #expect(!finished.isSet)  // content still pending

        let context = try paris.encoded()
        await Task.detached {
            receiver.deliver(context)
            session.hasContentPending = false
        }.value
        await task.value
        #expect(store.snapshot == paris)
        #expect(WatchStore(fileURL: file).snapshot == paris)
        #expect(reloads.value == 1)
        #expect(reloads.recommendations == 1)
    }

    /// Without a session (unsupported, or the DEBUG sample) there is nothing to wait for.
    @Test func backgroundTaskWithoutSessionReturns() async {
        let receiver = WatchSessionReceiver(store: WatchStore(fileURL: nil), session: nil)
        await receiver.finishDeliveries()
    }
}
