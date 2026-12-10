import Foundation

public enum ForecastRequest {
    static let surfaceVariables = [
        "temperature_2m", "dew_point_2m", "relative_humidity_2m",
        "wind_speed_10m", "wind_gusts_10m", "visibility",
        "cloud_cover", "cloud_cover_low", "cloud_cover_mid", "cloud_cover_high",
    ]
    static let levelPrefixes = [
        "wind_speed", "wind_direction", "temperature", "relative_humidity", "geopotential_height",
    ]

    public static func url(for coordinate: Coordinate) -> URL {
        let levelVariables = PressureLevel.allCases.flatMap { level in
            levelPrefixes.map { "\($0)_\(level.rawValue)hPa" }
        }
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(coordinate.longitude)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "8"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "wind_speed_unit", value: "ms"),
            URLQueryItem(name: "hourly", value: (surfaceVariables + levelVariables).joined(separator: ",")),
        ]
        return components.url!
    }
}
