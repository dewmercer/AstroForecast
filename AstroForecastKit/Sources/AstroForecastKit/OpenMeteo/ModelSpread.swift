import Foundation

/// How far the big global weather models disagree on cloud, as a check on the forecast's confidence: a small
/// request for ECMWF's, GFS's and ICON's total cloud cover, separate from the chosen model's full forecast.
public enum ModelSpread {
    /// The models compared: three independent global models, available everywhere.
    public static let models: [WeatherModel] = [.ecmwf, .gfs, .icon]
    /// A night whose dark hours average at least this many points between the highest and lowest model's
    /// cloud cover is low confidence.
    public static let disagreement: Double = 40

    public static func url(for coordinate: Coordinate) -> URL { url(for: [coordinate]) }

    public static func url(for coordinates: [Coordinate]) -> URL {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = Coordinate.openMeteoQueryItems(coordinates) + [
            URLQueryItem(name: "hourly", value: "cloud_cover"),
            URLQueryItem(name: "models", value: models.map(\.rawValue).joined(separator: ",")),
            URLQueryItem(name: "forecast_days", value: "8"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        return components.url!
    }

    /// Each hour's spread: the highest model's cloud cover minus the lowest's, for hours at least two models
    /// cover.
    public static func cloudSpread(from data: Data) throws -> [Date: Double] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        let columns = models.compactMap { response.hourly["cloud_cover_\($0.rawValue)"] }
        guard let times = response.hourly["time"] else { return [:] }
        var result: [Date: Double] = [:]
        for (index, time) in times.enumerated() {
            guard let time else { continue }
            let values = columns.compactMap { $0.indices.contains(index) ? $0[index] : nil }
            guard values.count >= 2, let high = values.max(), let low = values.min() else { continue }
            result[Date(timeIntervalSince1970: time)] = high - low
        }
        return result
    }

    private struct Response: Decodable {
        let hourly: [String: [Double?]]
    }
}
