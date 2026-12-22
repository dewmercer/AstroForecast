// AstroForecastTests/TestSupport.swift
//
// Purpose:
//   Shared test support for the app tests: fixtures, a stub HTTP fetcher, a settable clock, temporary
//   storage, the forecast harness, sample forecasts, and fake widget reloader and notification center.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
import UserNotifications
@testable import AstroForecast

/// A class in the test bundle, to find its resources.
private final class BundleToken {}

/// Reads a JSON fixture bundled with the tests.
/// - Parameter name: The fixture's file name, without the extension.
/// - Returns: The file's contents.
/// - Throws: An error when the fixture file is missing or unreadable.
func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle(for: BundleToken.self).url(forResource: name, withExtension: "json"))
    return try Data(contentsOf: url)
}

/// Serves the London fixtures, fails every request when offline, and can hold requests at a gate.
final class StubFetcher: HTTPFetching, @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// Whether every request fails.
    private var _offline = false
    /// Forecast and air-quality requests served.
    private var _callCount = 0
    /// Whether new requests wait at the gate.
    private var _gating = false
    /// Whether place searches find nothing.
    private var _emptySearch = false
    /// The requests waiting at the gate.
    private var _held: [CheckedContinuation<Void, Never>] = []
    /// Held requests whose task was cancelled.
    private var _cancelledCount = 0
    /// Every weather forecast request.
    private var _forecastURLs: [URL] = []
    /// Every request for several places.
    private var _combinedURLs: [URL] = []

    /// Forecast and air-quality requests served so far.
    var callCount: Int { lock.withLock { _callCount } }
    /// Every weather forecast request, oldest first.
    var forecastURLs: [URL] { lock.withLock { _forecastURLs } }
    /// Requests for several places at once (`OpenMeteoClient.prefetch`), which fail, outside the counts.
    var combinedURLs: [URL] { lock.withLock { _combinedURLs } }
    /// Requests currently held at the gate.
    var heldCount: Int { lock.withLock { _held.count } }
    /// Held requests that found their task cancelled when released.
    var cancelledCount: Int { lock.withLock { _cancelledCount } }

    /// While on, every request fails.
    /// - Parameter value: On or off.
    func setOffline(_ value: Bool) { lock.withLock { _offline = value } }
    /// While on, place searches find nothing.
    /// - Parameter value: On or off.
    func setEmptySearch(_ value: Bool) { lock.withLock { _emptySearch = value } }
    /// While on, new requests wait until `releaseHeld()`.
    /// - Parameter value: On or off.
    func setGating(_ value: Bool) { lock.withLock { _gating = value } }

    /// Lets every held request go on.
    func releaseHeld() {
        let held = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            defer { _held.removeAll() }
            return _held
        }
        held.forEach { $0.resume() }
    }

    /// Answers a request from the fixtures.
    /// - Parameter url: The request.
    /// - Returns: The fixture body.
    /// - Throws: `URLError(.notConnectedToInternet)` while offline or for a combined request, or `CancellationError`
    ///   when a held request's task was cancelled.
    func data(from url: URL) async throws -> Data {
        // The models' cloud spread (`ModelSpread`) is answered at once with none, outside the counts and the gate:
        // these tests are about the forecast and air quality requests.
        if url.query?.contains("hourly=cloud_cover&") == true { return Data(#"{"hourly":{}}"#.utf8) }
        if url.query?.contains("latitude=") == true, url.query?.contains(",") == true,
           URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
               .first(where: { $0.name == "latitude" })?.value?.contains(",") == true {
            lock.withLock { _combinedURLs.append(url) }
            throw URLError(.notConnectedToInternet)
        }
        let (offline, gating, emptySearch) = lock.withLock {
            _callCount += 1
            if url.host == "api.open-meteo.com" { _forecastURLs.append(url) }
            return (_offline, _gating, _emptySearch)
        }
        if gating {
            await withCheckedContinuation { continuation in
                lock.withLock { _held.append(continuation) }
            }
            if Task.isCancelled {
                lock.withLock { _cancelledCount += 1 }
                throw CancellationError()
            }
        }
        if offline { throw URLError(.notConnectedToInternet) }
        switch url.host {
        case "api.open-meteo.com": return try fixture("forecast-london")
        case "air-quality-api.open-meteo.com": return try fixture("air-quality-london")
        case "geocoding-api.open-meteo.com": return emptySearch ? Data("{}".utf8) : try fixture("geocoding-paris-fr")
        default: throw URLError(.badURL)
        }
    }
}

/// A clock tests can move forward.
final class Clock: @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// The current time.
    private var _now: Date
    /// - Parameter now: The start time.
    init(_ now: Date) { _now = now }
    /// The current time.
    var now: Date { lock.withLock { _now } }
    /// - Parameter hours: How far to move the clock.
    func advance(hours: Double) { lock.withLock { _now = _now.addingTimeInterval(hours * 3600) } }
}

/// Polls `condition` until it holds, failing the test after about two seconds.
/// - Parameters:
///   - condition: The condition.
///   - sourceLocation: Where a timeout is reported; the caller's by default.
/// - Throws: `CancellationError` if the task is cancelled while waiting.
@MainActor
func waitUntil(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    for _ in 0..<400 {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("Timed out waiting for condition", sourceLocation: sourceLocation)
}

/// A temp directory and a uniquely named defaults suite, both removed when the last reference goes.
final class TestStorage {
    /// A unique temp directory.
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("AFTests-\(UUID().uuidString)")
    /// A unique defaults suite name.
    let suiteName = "Harness-\(UUID().uuidString)"
    /// The defaults suite.
    let defaults: UserDefaults

    /// Opens the defaults suite.
    init() { defaults = UserDefaults(suiteName: suiteName)! }

    /// Removes the directory and the suite.
    deinit {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suiteName)
    }
}

/// A place store, client and forecast view model over the London fixtures, in a temp directory.
@MainActor
struct Harness {
    /// The stub fetcher.
    let fetcher = StubFetcher()
    /// The clock.
    let clock: Clock
    /// The place store.
    let places: PlaceStore
    /// The forecast cache.
    let cache: ForecastCache
    /// The client on the stub and cache.
    let client: OpenMeteoClient
    /// The temp directory and settings suite, cleaned up when the harness goes.
    let storage = TestStorage()
    /// Settings over their own suite, so selections never leak between tests or into the app's defaults.
    var defaults: UserDefaults { storage.defaults }
    /// The settings.
    let settings: AppSettings
    /// The forecast view model.
    let viewModel: ForecastViewModel
    /// London.
    let london = Place(name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!)
    /// Paris.
    let paris = Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!)

    /// `now` defaults to mid-afternoon of the fixture's first day, as in the Kit's ForecastBuilderTests.
    /// - Parameter now: The clock's start, or nil for the default.
    /// - Throws: An error when the forecast fixture is missing or can't be decoded.
    init(now: Date? = nil) throws {
        let firstHour = try OpenMeteoDecoder.forecast(from: fixture("forecast-london")).hours[0].time
        let clock = Clock(now ?? firstHour.addingTimeInterval(15 * 3600))
        self.clock = clock
        let root = storage.root
        places = PlaceStore(fileURL: root.appendingPathComponent("places.json"))
        let cache = ForecastCache(directory: root.appendingPathComponent("forecasts"))
        self.cache = cache
        let client = OpenMeteoClient(fetcher: fetcher, cache: cache, now: { clock.now })
        self.client = client
        let settings = AppSettings(defaults: storage.defaults, notificationCenter: FakeNotificationCenter())
        self.settings = settings
        viewModel = ForecastViewModel(client: client, places: places, settings: settings, now: { clock.now })
    }
}

/// Two days of clear, calm hours in London from noon on 23 December 2026, the eve of a full Moon,
/// so the Moon limits deep sky all night. Afternoon on the 23rd is a sensible `now`.
enum MoonlitLondon {
    /// Noon on 23 December 2026, London time.
    static let start: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!
    }()
    /// 15:00 that day.
    static let afternoon = start.addingTimeInterval(3 * 3600)

    /// The 48 clear hours.
    /// - Parameter fetchedAt: When it was fetched.
    /// - Returns: The bundle.
    static func bundle(fetchedAt: Date) -> ForecastBundle {
        let hours = (0..<48).map { offset in
            WeatherHour(time: start.addingTimeInterval(Double(offset) * 3600), temperature: 5, dewPoint: -5,
                        relativeHumidity: 50, windSpeed10m: 1, windGusts10m: 2, visibility: 30000,
                        cloudCover: 0, cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:])
        }
        let weather = WeatherForecast(timeZone: TimeZone(identifier: "Europe/London")!, hours: hours)
        return ForecastBundle(weather: weather, aerosol: [:], fetchedAt: fetchedAt)
    }

    /// A harness at `afternoon` whose cache holds a fresh moonlit forecast for London.
    /// - Returns: The harness.
    /// - Throws: An error from building the harness or saving to the cache.
    @MainActor static func harness() throws -> Harness {
        let h = try Harness(now: afternoon)
        try h.cache.save(bundle(fetchedAt: afternoon), for: h.london.coordinate)
        return h
    }
}

/// London around the new Moon of 9 December 2026: overcast on the evening of the 9th, then clear on the 10th.
enum CloudyThenClear {
    /// Noon on 9 December 2026, London time.
    static let start: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!
    }()
    /// 15:00 that day.
    static let afternoon = start.addingTimeInterval(3 * 3600)

    /// 24 overcast hours, then 24 clear ones.
    /// - Parameter fetchedAt: When it was fetched.
    /// - Returns: The bundle.
    static func bundle(fetchedAt: Date) -> ForecastBundle {
        let hours = (0..<48).map { offset in
            let cloud: Double = offset < 24 ? 100 : 0
            return WeatherHour(time: start.addingTimeInterval(Double(offset) * 3600), temperature: 5, dewPoint: -5,
                               relativeHumidity: 50, windSpeed10m: 1, windGusts10m: 2, visibility: 30000,
                               cloudCover: cloud, cloudCoverLow: cloud, cloudCoverMid: cloud, cloudCoverHigh: cloud,
                               levels: [:])
        }
        let weather = WeatherForecast(timeZone: TimeZone(identifier: "Europe/London")!, hours: hours)
        return ForecastBundle(weather: weather, aerosol: [:], fetchedAt: fetchedAt)
    }

    /// A harness at `afternoon` whose cache holds a fresh cloudy-then-clear forecast for London.
    /// - Returns: The harness.
    /// - Throws: An error from building the harness or saving to the cache.
    @MainActor static func harness() throws -> Harness {
        let h = try Harness(now: afternoon)
        try h.cache.save(bundle(fetchedAt: afternoon), for: h.london.coordinate)
        return h
    }
}
/// Test helpers.
extension NightForecast {
    /// Whether the Moon limits the deep-sky score.
    var deepSkyLimitedByMoon: Bool {
        if case .moon = deepSky.limitingFactor { return true }
        return false
    }
}

/// Counts widget reloads instead of asking WidgetKit.
@MainActor
final class FakeWidgetReloader: WidgetReloading {
    /// Reloads so far.
    private(set) var count = 0
    /// Counts a reload.
    func reloadAll() { count += 1 }
}

/// Records requests instead of delivering them, and answers the permission prompt with `grants`.
final class FakeNotificationCenter: NotificationCenterProtocol, @unchecked Sendable {
    /// Guards the mutable state.
    private let lock = NSLock()
    /// Every request added.
    private var _requests: [UNNotificationRequest] = []
    /// Every id removed.
    private var _removedIdentifiers: [String] = []
    /// The pending requests by id.
    private var _pending: [String: UNNotificationRequest] = [:]
    /// The permission prompt's answer.
    private let grants: Bool

    /// - Parameter grants: Whether permission is granted; true by default.
    init(grants: Bool = true) { self.grants = grants }

    /// Every request added, oldest first.
    var requests: [UNNotificationRequest] { lock.withLock { _requests } }
    /// Every id removed, oldest first.
    var removedIdentifiers: [String] { lock.withLock { _removedIdentifiers } }
    /// Requests not yet removed; as in UNUserNotificationCenter, adding an existing id replaces it.
    var pending: [String: UNNotificationRequest] { lock.withLock { _pending } }

    /// The hook run while adding, or nil.
    private var _afterAdd: (@MainActor @Sendable () -> Void)?
    /// Runs once the request is pending but before `add` returns, as if it happened while adding.
    /// - Parameter hook: The hook, or nil for none.
    func setAfterAdd(_ hook: (@MainActor @Sendable () -> Void)?) { lock.withLock { _afterAdd = hook } }

    /// Records a request as pending.
    /// - Parameter request: The request.
    /// - Throws: Never; the signature is the protocol's.
    func add(_ request: UNNotificationRequest) async throws {
        let hook = lock.withLock {
            _requests.append(request)
            _pending[request.identifier] = request
            return _afterAdd
        }
        if let hook { await hook() }
    }

    /// - Returns: `grants`.
    /// - Throws: Never; the signature is the protocol's.
    func requestAuthorization() async throws -> Bool { grants }

    /// Records and removes pending requests.
    /// - Parameter identifiers: Their ids.
    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        lock.withLock {
            _removedIdentifiers += identifiers
            identifiers.forEach { _pending[$0] = nil }
        }
    }
}
