// AstroForecastKit/Sources/AstroForecastKit/OpenMeteo/OpenMeteoClient.swift
//
// Purpose:
//   The Open-Meteo client: fetches a place's forecast, aerosols and model spread together, serves a
//   fresh cached copy when it can, falls back to the cache when the network fails, prefetches other
//   places in combined requests, and runs place searches.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Something that can fetch a URL's body; the client's only network dependency, so tests can replace it.
public protocol HTTPFetching: Sendable {
    /// Fetches a URL.
    /// - Parameter url: The URL.
    /// - Returns: The response body.
    /// - Throws: A network error, or `OpenMeteoError.http` for a non-2xx status.
    func data(from url: URL) async throws -> Data
}

/// Fetches over `URLSession`, treating any status outside 200...299 as an error.
public struct URLSessionFetcher: HTTPFetching {
    /// The session requests go through.
    private let session: URLSession

    /// Creates a fetcher.
    /// - Parameter session: The session to use; the shared session by default.
    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Fetches a URL.
    /// - Parameter url: The URL.
    /// - Returns: The response body.
    /// - Throws: `URLError` when the request fails, or `OpenMeteoError.http` for a non-2xx status.
    public func data(from url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw OpenMeteoError.http(http.statusCode)
        }
        return data
    }
}

/// Fetches and caches forecasts and searches for places. An actor, so concurrent requests are serialized.
public actor OpenMeteoClient {
    /// Cache younger than this, in seconds, is served without fetching.
    static let freshnessInterval: TimeInterval = 3600
    /// Cache younger than this, in seconds, is served even when a manual refresh is requested.
    static let manualRefreshInterval: TimeInterval = 600

    /// How URLs are fetched.
    private let fetcher: HTTPFetching
    /// Where bundles are cached.
    private let cache: ForecastCache
    /// The current time (replaceable in tests).
    private let now: @Sendable () -> Date

    /// Creates a client.
    /// - Parameters:
    ///   - fetcher: How URLs are fetched.
    ///   - cache: Where bundles are cached.
    ///   - now: The current time; the system clock by default.
    public init(fetcher: HTTPFetching, cache: ForecastCache, now: @escaping @Sendable () -> Date = Date.init) {
        self.fetcher = fetcher
        self.cache = cache
        self.now = now
    }

    /// The forecast from `model` (best match filling its gaps), cached per model.
    /// - Parameters:
    ///   - coordinate: The place.
    ///   - model: The weather model; best match by default.
    ///   - forceRefresh: True for a manual refresh, which refetches a cache older than ten minutes instead of an
    ///     hour.
    /// - Returns: The fresh or cached forecast. Aerosols and the model spread are best effort and may be empty.
    /// - Throws: `OpenMeteoError.decoding` when the weather can't be decoded, `OpenMeteoError.http` for a failed
    ///   status, or `OpenMeteoError.offlineNoCache` when the fetch failed otherwise; each only when there is no
    ///   cached forecast to fall back on.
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
    /// - Parameters:
    ///   - coordinates: The places; ones on the same forecast-grid point are fetched once.
    ///   - model: The weather model; best match by default.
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

    /// Fetches several places in one request per endpoint and caches each place's bundle. Best effort: a place
    /// whose weather fails to decode is skipped, and missing aerosols or spread leave those parts empty.
    /// - Parameters:
    ///   - coordinates: The places (at most `prefetchBatch`).
    ///   - model: The weather model.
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
    /// - Parameters:
    ///   - data: The combined response body.
    ///   - count: The number of places requested.
    /// - Returns: One body per place, in request order, or nil.
    static func split(_ data: Data, count: Int) -> [Data]? {
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [Any], array.count == count else { return nil }
        let parts = array.compactMap { try? JSONSerialization.data(withJSONObject: $0) }
        return parts.count == count ? parts : nil
    }

    /// Searches for places by name.
    /// - Parameters:
    ///   - query: The name typed by the user.
    ///   - languageCode: The language for result names, e.g. "en".
    /// - Returns: Up to ten matches.
    /// - Throws: The fetcher's error when the request fails, or `OpenMeteoError.decoding` for a malformed answer.
    public func search(_ query: String, languageCode: String) async throws -> [GeocodingResult] {
        let data = try await fetcher.data(from: GeocodingRequest.url(query: query, languageCode: languageCode))
        do {
            return try GeocodingDecoder.results(from: data)
        } catch {
            throw OpenMeteoError.decoding
        }
    }
}
