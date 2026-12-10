import Foundation

public enum AirQualityRequest {
    public static func url(for coordinate: Coordinate) -> URL {
        let posix = Locale(identifier: "en_US_POSIX")
        var components = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", locale: posix, coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", locale: posix, coordinate.longitude)),
            URLQueryItem(name: "hourly", value: "aerosol_optical_depth"),
            URLQueryItem(name: "forecast_days", value: "5"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        return components.url!
    }
}

public enum AirQualityDecoder {
    /// Aerosol optical depth keyed by hour. Hours with a null value are omitted.
    public static func aerosolOpticalDepth(from data: Data) throws -> [Date: Double] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        var result: [Date: Double] = [:]
        for (time, value) in zip(response.hourly.time, response.hourly.aerosolOpticalDepth) {
            if let value {
                result[Date(timeIntervalSince1970: time)] = value
            }
        }
        return result
    }

    private struct Response: Decodable {
        struct Hourly: Decodable {
            let time: [TimeInterval]
            let aerosolOpticalDepth: [Double?]

            enum CodingKeys: String, CodingKey {
                case time
                case aerosolOpticalDepth = "aerosol_optical_depth"
            }
        }
        let hourly: Hourly
    }
}
