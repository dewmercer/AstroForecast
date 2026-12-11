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

    public func search(_ query: String, languageCode: String) async throws -> [GeocodingResult] {
        let data = try await fetcher.data(from: GeocodingRequest.url(query: query, languageCode: languageCode))
        do {
            return try GeocodingDecoder.results(from: data)
        } catch {
            throw OpenMeteoError.decoding
        }
    }
}
