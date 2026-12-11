import AstroForecastKit
import Foundation
import Testing
import UserNotifications
@testable import AstroForecast

private final class BundleToken {}

func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle(for: BundleToken.self).url(forResource: name, withExtension: "json"))
    return try Data(contentsOf: url)
}

/// Serves the London fixtures, fails every request when offline, and can hold requests at a gate.
final class StubFetcher: HTTPFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var _offline = false
    private var _callCount = 0
    private var _gating = false
    private var _emptySearch = false
    private var _held: [CheckedContinuation<Void, Never>] = []
    private var _cancelledCount = 0
    private var _forecastURLs: [URL] = []
    private var _combinedURLs: [URL] = []

    var callCount: Int { lock.withLock { _callCount } }
    /// Every weather forecast request, oldest first.
    var forecastURLs: [URL] { lock.withLock { _forecastURLs } }
    /// Requests for several places at once (`OpenMeteoClient.prefetch`), which fail, outside the counts.
    var combinedURLs: [URL] { lock.withLock { _combinedURLs } }
    /// Requests currently held at the gate.
    var heldCount: Int { lock.withLock { _held.count } }
    /// Held requests that found their task cancelled when released.
    var cancelledCount: Int { lock.withLock { _cancelledCount } }

    func setOffline(_ value: Bool) { lock.withLock { _offline = value } }
    /// While on, place searches find nothing.
    func setEmptySearch(_ value: Bool) { lock.withLock { _emptySearch = value } }
    /// While on, new requests wait until `releaseHeld()`.
    func setGating(_ value: Bool) { lock.withLock { _gating = value } }

    func releaseHeld() {
        let held = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            defer { _held.removeAll() }
            return _held
        }
        held.forEach { $0.resume() }
    }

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

final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var _now: Date
    init(_ now: Date) { _now = now }
    var now: Date { lock.withLock { _now } }
    func advance(hours: Double) { lock.withLock { _now = _now.addingTimeInterval(hours * 3600) } }
}

/// Polls `condition` until it holds, failing the test after about two seconds.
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
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("AFTests-\(UUID().uuidString)")
    let suiteName = "Harness-\(UUID().uuidString)"
    let defaults: UserDefaults

    init() { defaults = UserDefaults(suiteName: suiteName)! }

    deinit {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suiteName)
    }
}

/// A place store, client and forecast view model over the London fixtures, in a temp directory.
@MainActor
struct Harness {
    let fetcher = StubFetcher()
    let clock: Clock
    let places: PlaceStore
    let cache: ForecastCache
    let client: OpenMeteoClient
    /// The temp directory and settings suite, cleaned up when the harness goes.
    let storage = TestStorage()
    /// Settings over their own suite, so selections never leak between tests or into the app's defaults.
    var defaults: UserDefaults { storage.defaults }
    let settings: AppSettings
    let viewModel: ForecastViewModel
    let london = Place(name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!)
    let paris = Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!)

    /// `now` defaults to mid-afternoon of the fixture's first day, as in the Kit's ForecastBuilderTests.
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
    static let start: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!
    }()
    static let afternoon = start.addingTimeInterval(3 * 3600)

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
    @MainActor static func harness() throws -> Harness {
        let h = try Harness(now: afternoon)
        try h.cache.save(bundle(fetchedAt: afternoon), for: h.london.coordinate)
        return h
    }
}

/// London around the new Moon of 9 December 2026: overcast on the evening of the 9th, then clear on the 10th.
enum CloudyThenClear {
    static let start: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!
    }()
    static let afternoon = start.addingTimeInterval(3 * 3600)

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

    @MainActor static func harness() throws -> Harness {
        let h = try Harness(now: afternoon)
        try h.cache.save(bundle(fetchedAt: afternoon), for: h.london.coordinate)
        return h
    }
}
extension NightForecast {
    var deepSkyLimitedByMoon: Bool {
        if case .moon = deepSky.limitingFactor { return true }
        return false
    }
}

/// Counts widget reloads instead of asking WidgetKit.
@MainActor
final class FakeWidgetReloader: WidgetReloading {
    private(set) var count = 0
    func reloadAll() { count += 1 }
}

/// Records requests instead of delivering them, and answers the permission prompt with `grants`.
final class FakeNotificationCenter: NotificationCenterProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [UNNotificationRequest] = []
    private var _removedIdentifiers: [String] = []
    private var _pending: [String: UNNotificationRequest] = [:]
    private let grants: Bool

    init(grants: Bool = true) { self.grants = grants }

    var requests: [UNNotificationRequest] { lock.withLock { _requests } }
    var removedIdentifiers: [String] { lock.withLock { _removedIdentifiers } }
    /// Requests not yet removed; as in UNUserNotificationCenter, adding an existing id replaces it.
    var pending: [String: UNNotificationRequest] { lock.withLock { _pending } }

    private var _afterAdd: (@MainActor @Sendable () -> Void)?
    /// Runs once the request is pending but before `add` returns, as if it happened while adding.
    func setAfterAdd(_ hook: (@MainActor @Sendable () -> Void)?) { lock.withLock { _afterAdd = hook } }

    func add(_ request: UNNotificationRequest) async throws {
        let hook = lock.withLock {
            _requests.append(request)
            _pending[request.identifier] = request
            return _afterAdd
        }
        if let hook { await hook() }
    }

    func requestAuthorization() async throws -> Bool { grants }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        lock.withLock {
            _removedIdentifiers += identifiers
            identifiers.forEach { _pending[$0] = nil }
        }
    }
}
