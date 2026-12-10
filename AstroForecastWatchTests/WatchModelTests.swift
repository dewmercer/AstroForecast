import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecastWatch

/// Always fails, as when the watch is offline.
private struct OfflineFetcher: HTTPFetching {
    func data(from url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }
}

private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private final class FetchCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

/// Serves the sample London forecast, fetched at `WatchSample.now`.
private func sampleFetch() throws -> @Sendable (Coordinate) async throws -> ForecastResult {
    let bundle = try #require(WatchSample.bundle())
    return { _ in ForecastResult(bundle: bundle, servedFromCacheAfterError: false) }
}

@MainActor
struct WatchModelTests {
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

    @Test func staleAfterSixHoursWhenFetchFails() async throws {
        let sample = try #require(WatchSample.bundle())
        let snapshot = WatchSample.snapshot
        let coordinate = WatchSample.london.coordinate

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
    }
}
