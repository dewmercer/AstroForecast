import Foundation

public enum OpenMeteoError: Error, Equatable {
    case http(Int)
    case decoding
    case offlineNoCache
}

public struct ForecastBundle: Codable, Sendable, Equatable {
    public let weather: WeatherForecast
    public let aerosol: [Date: Double]
    public let fetchedAt: Date
    /// How far the global models disagree on cloud, by hour (`ModelSpread`); empty when unknown.
    public let cloudSpread: [Date: Double]

    public init(weather: WeatherForecast, aerosol: [Date: Double], fetchedAt: Date, cloudSpread: [Date: Double] = [:]) {
        self.weather = weather
        self.aerosol = aerosol
        self.fetchedAt = fetchedAt
        self.cloudSpread = cloudSpread
    }

    private enum CodingKeys: String, CodingKey { case weather, aerosol, fetchedAt, cloudSpread }

    /// A bundle cached before the spread was fetched reads with none.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(weather: try c.decode(WeatherForecast.self, forKey: .weather),
                  aerosol: try c.decode([Date: Double].self, forKey: .aerosol),
                  fetchedAt: try c.decode(Date.self, forKey: .fetchedAt),
                  cloudSpread: try c.decodeIfPresent([Date: Double].self, forKey: .cloudSpread) ?? [:])
    }
}

public struct ForecastResult: Sendable {
    public let bundle: ForecastBundle
    public let servedFromCacheAfterError: Bool

    public init(bundle: ForecastBundle, servedFromCacheAfterError: Bool) {
        self.bundle = bundle
        self.servedFromCacheAfterError = servedFromCacheAfterError
    }
}

/// On-disk JSON cache of forecast bundles, one file per coordinate rounded to 2 places.
public final class ForecastCache: Sendable {
    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// Best match keeps the name earlier versions used; another model adds its identifier.
    private func fileURL(for coordinate: Coordinate, model: WeatherModel) -> URL {
        let rounded = coordinate.rounded(toPlaces: 2)
        let lat = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), rounded.latitude)
        let lon = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), rounded.longitude)
        let suffix = model == .bestMatch ? "" : "_\(model.rawValue)"
        return directory.appendingPathComponent("forecast_\(lat)_\(lon)\(suffix).json")
    }

    public func load(for coordinate: Coordinate, model: WeatherModel = .bestMatch) -> ForecastBundle? {
        guard let data = try? Data(contentsOf: fileURL(for: coordinate, model: model)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(ForecastBundle.self, from: data)
    }

    public func save(_ bundle: ForecastBundle, for coordinate: Coordinate, model: WeatherModel = .bestMatch) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(bundle)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL(for: coordinate, model: model), options: .atomic)
    }
}
