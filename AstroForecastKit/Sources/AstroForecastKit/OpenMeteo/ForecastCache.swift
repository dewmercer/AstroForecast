// AstroForecastKit/Sources/AstroForecastKit/OpenMeteo/ForecastCache.swift
//
// Purpose:
//   The forecast bundle (weather, aerosols and model spread) and its on-disk JSON cache, one file per
//   forecast-grid point and weather model, plus the errors fetching can report.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Why a forecast couldn't be fetched.
public enum OpenMeteoError: Error, Equatable {
    /// The server answered with this HTTP status code (not 2xx).
    case http(Int)
    /// The response wasn't the expected JSON.
    case decoding
    /// The fetch failed and there was no cached forecast to fall back on.
    case offlineNoCache
}

/// Everything fetched for one place: the weather, aerosols and model spread, and when it was fetched.
public struct ForecastBundle: Codable, Sendable, Equatable {
    /// The weather forecast.
    public let weather: WeatherForecast
    /// Aerosol optical depth by hour.
    public let aerosol: [Date: Double]
    /// When the bundle was fetched.
    public let fetchedAt: Date
    /// How far the global models disagree on cloud, by hour (`ModelSpread`); empty when unknown.
    public let cloudSpread: [Date: Double]

    /// Creates a bundle.
    /// - Parameters:
    ///   - weather: The weather forecast.
    ///   - aerosol: Aerosol optical depth by hour.
    ///   - fetchedAt: When it was fetched.
    ///   - cloudSpread: The models' cloud spread by hour; none by default.
    public init(weather: WeatherForecast, aerosol: [Date: Double], fetchedAt: Date, cloudSpread: [Date: Double] = [:]) {
        self.weather = weather
        self.aerosol = aerosol
        self.fetchedAt = fetchedAt
        self.cloudSpread = cloudSpread
    }

    /// The JSON keys.
    private enum CodingKeys: String, CodingKey { case weather, aerosol, fetchedAt, cloudSpread }

    /// A bundle cached before the spread was fetched reads with none.
    /// - Parameter decoder: The decoder.
    /// - Throws: `DecodingError` when the weather, aerosol or fetch time is missing or malformed.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(weather: try c.decode(WeatherForecast.self, forKey: .weather),
                  aerosol: try c.decode([Date: Double].self, forKey: .aerosol),
                  fetchedAt: try c.decode(Date.self, forKey: .fetchedAt),
                  cloudSpread: try c.decodeIfPresent([Date: Double].self, forKey: .cloudSpread) ?? [:])
    }
}

/// A forecast as served to the app: the bundle, and whether it came from the cache because fetching failed.
public struct ForecastResult: Sendable {
    /// The forecast.
    public let bundle: ForecastBundle
    /// True when the network failed and the cached bundle was served instead.
    public let servedFromCacheAfterError: Bool

    /// Creates a result.
    /// - Parameters:
    ///   - bundle: The forecast.
    ///   - servedFromCacheAfterError: True when it is a cached fallback after a failed fetch.
    public init(bundle: ForecastBundle, servedFromCacheAfterError: Bool) {
        self.bundle = bundle
        self.servedFromCacheAfterError = servedFromCacheAfterError
    }
}

/// On-disk JSON cache of forecast bundles, one file per point of the forecast grid (`Coordinate.forecastGrid`).
public final class ForecastCache: Sendable {
    /// The folder holding the cache files.
    private let directory: URL

    /// Creates a cache in a folder (created on first save).
    /// - Parameter directory: The folder.
    public init(directory: URL) {
        self.directory = directory
    }

    /// Best match keeps the name earlier versions used; another model adds its identifier.
    /// - Parameters:
    ///   - coordinate: The place (its forecast-grid point names the file).
    ///   - model: The weather model.
    /// - Returns: The cache file's URL.
    private func fileURL(for coordinate: Coordinate, model: WeatherModel) -> URL {
        let grid = coordinate.forecastGrid
        let lat = grid.latitude.openMeteoText, lon = grid.longitude.openMeteoText
        let suffix = model == .bestMatch ? "" : "_\(model.rawValue)"
        return directory.appendingPathComponent("forecast_\(lat)_\(lon)\(suffix).json")
    }

    /// Reads a cached bundle.
    /// - Parameters:
    ///   - coordinate: The place.
    ///   - model: The weather model; best match by default.
    /// - Returns: The bundle, or nil when there is none or it can't be read.
    public func load(for coordinate: Coordinate, model: WeatherModel = .bestMatch) -> ForecastBundle? {
        guard let data = try? Data(contentsOf: fileURL(for: coordinate, model: model)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(ForecastBundle.self, from: data)
    }

    /// Writes a bundle, replacing any earlier one for the same grid point and model.
    /// - Parameters:
    ///   - bundle: The bundle.
    ///   - coordinate: The place.
    ///   - model: The weather model; best match by default.
    /// - Throws: `EncodingError` if the bundle can't be encoded, or a file-system error if the folder can't be
    ///   created or the file written.
    public func save(_ bundle: ForecastBundle, for coordinate: Coordinate, model: WeatherModel = .bestMatch) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(bundle)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL(for: coordinate, model: model), options: .atomic)
    }
}
