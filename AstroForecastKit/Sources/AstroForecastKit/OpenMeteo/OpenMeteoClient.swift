import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol HTTPFetching: Sendable {
    func data(from url: URL) async throws -> Data
}

public struct URLSessionFetcher: HTTPFetching {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(from url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw OpenMeteoError.http(http.statusCode)
        }
        return data
    }
}

public actor OpenMeteoClient {
    /// Cache younger than this is served without fetching.
    static let freshnessInterval: TimeInterval = 3600
    /// Cache younger than this is served even when a manual refresh is requested.
    static let manualRefreshInterval: TimeInterval = 600

    private let fetcher: HTTPFetching
    private let cache: ForecastCache
    private let now: @Sendable () -> Date

    public init(fetcher: HTTPFetching, cache: ForecastCache, now: @escaping @Sendable () -> Date = Date.init) {
        self.fetcher = fetcher
        self.cache = cache
        self.now = now
    }

    /// The forecast from `model` (best match filling its gaps), cached per model.
    public func forecast(
        for coordinate: Coordinate, model: WeatherModel = .bestMatch, forceRefresh: Bool
    ) async throws -> ForecastResult {
        let cached = cache.load(for: coordinate, model: model)
        if let cached {
            let age = now().timeIntervalSince(cached.fetchedAt)
            let limit = forceRefresh ? Self.manualRefreshInterval : Self.freshnessInterval
            if age >= 0 && age < limit {
                return ForecastResult(bundle: cached, servedFromCacheAfterError: false)
            }
        }

        let fetcher = self.fetcher
        async let weatherData = fetcher.data(from: ForecastRequest.url(for: coordinate, model: model))
        async let aerosolData = fetcher.data(from: AirQualityRequest.url(for: coordinate))
        async let spreadData = fetcher.data(from: ModelSpread.url(for: coordinate))

        let weather: WeatherForecast
        do {
            let data = try await weatherData
            do {
                weather = try OpenMeteoDecoder.forecast(from: data, model: model)
            } catch {
                throw OpenMeteoError.decoding
            }
        } catch {
            _ = try? await aerosolData  // do not leave the child tasks dangling
            _ = try? await spreadData
            if let cached {
                return ForecastResult(bundle: cached, servedFromCacheAfterError: true)
            }
            switch error as? OpenMeteoError {
            case .decoding: throw OpenMeteoError.decoding
            case .http(let status): throw OpenMeteoError.http(status)
            default: throw OpenMeteoError.offlineNoCache
            }
        }

        let aerosol = (try? AirQualityDecoder.aerosolOpticalDepth(from: try await aerosolData)) ?? [:]
        let spread = (try? ModelSpread.cloudSpread(from: try await spreadData)) ?? [:]
        let bundle = ForecastBundle(weather: weather, aerosol: aerosol, fetchedAt: now(), cloudSpread: spread)
        try? cache.save(bundle, for: coordinate, model: model)
        return ForecastResult(bundle: bundle, servedFromCacheAfterError: false)
    }

    /// How many places one combined request asks for at most.
    static let prefetchBatch = 10

    /// Warms the cache for these places (the other saved places, say) without returning anything: places whose
    /// cache is fresh are skipped, and the rest come in one request per endpoint, so switching to one later needs
    /// no network. Best effort: a failure leaves the caches as they were.
    public func prefetch(_ coordinates: [Coordinate], model: WeatherModel = .bestMatch) async {
        var seen: Set<Coordinate> = []
        let stale = coordinates.filter { coordinate in
            guard seen.insert(coordinate.forecastGrid).inserted else { return false }
            guard let cached = cache.load(for: coordinate, model: model) else { return true }
            let age = now().timeIntervalSince(cached.fetchedAt)
            return !(age >= 0 && age < Self.freshnessInterval)
        }
        if stale.count == 1 {
            _ = try? await forecast(for: stale[0], model: model, forceRefresh: false)
            return
        }
        for start in stride(from: 0, to: stale.count, by: Self.prefetchBatch) {
            await fetchTogether(Array(stale[start..<min(start + Self.prefetchBatch, stale.count)]), model: model)
        }
    }

    private func fetchTogether(_ coordinates: [Coordinate], model: WeatherModel) async {
        let fetcher = self.fetcher
        async let weatherData = fetcher.data(from: ForecastRequest.url(for: coordinates, model: model))
        async let aerosolData = fetcher.data(from: AirQualityRequest.url(for: coordinates))
        async let spreadData = fetcher.data(from: ModelSpread.url(for: coordinates))
        let weather = (try? await weatherData).flatMap { Self.split($0, count: coordinates.count) }
        let aerosol = (try? await aerosolData).flatMap { Self.split($0, count: coordinates.count) }
        let spread = (try? await spreadData).flatMap { Self.split($0, count: coordinates.count) }
        guard let weather else { return }
        let fetchedAt = now()
        for (index, coordinate) in coordinates.enumerated() {
            guard let forecast = try? OpenMeteoDecoder.forecast(from: weather[index], model: model) else { continue }
            let bundle = ForecastBundle(
                weather: forecast,
                aerosol: aerosol.flatMap { try? AirQualityDecoder.aerosolOpticalDepth(from: $0[index]) } ?? [:],
                fetchedAt: fetchedAt,
                cloudSpread: spread.flatMap { try? ModelSpread.cloudSpread(from: $0[index]) } ?? [:]
            )
            try? cache.save(bundle, for: coordinate, model: model)
        }
    }

    /// A combined response's places, each as the data of a single-place response; nil unless it is an array of
    /// `count` objects.
    static func split(_ data: Data, count: Int) -> [Data]? {
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [Any], array.count == count else { return nil }
        let parts = array.compactMap { try? JSONSerialization.data(withJSONObject: $0) }
        return parts.count == count ? parts : nil
    }

    public func search(_ query: String, languageCode: String) async throws -> [GeocodingResult] {
        let data = try await fetcher.data(from: GeocodingRequest.url(query: query, languageCode: languageCode))
        do {
            return try GeocodingDecoder.results(from: data)
        } catch {
            throw OpenMeteoError.decoding
        }
    }
}
