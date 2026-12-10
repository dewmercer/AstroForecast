import Foundation

public struct GeocodingResult: Sendable, Equatable, Identifiable {
    public let id: Int
    public let name: String
    public let admin1: String?
    public let country: String?
    public let coordinate: Coordinate

    public init(id: Int, name: String, admin1: String?, country: String?, coordinate: Coordinate) {
        self.id = id
        self.name = name
        self.admin1 = admin1
        self.country = country
        self.coordinate = coordinate
    }

    /// "name, admin1, country", skipping missing parts.
    public var displayName: String {
        [name, admin1, country].compactMap { $0 }.joined(separator: ", ")
    }
}

public enum GeocodingRequest {
    public static func url(query: String, languageCode: String) -> URL {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: query),
            URLQueryItem(name: "count", value: "10"),
            URLQueryItem(name: "language", value: languageCode),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components.url!
    }
}

public enum GeocodingDecoder {
    /// Decodes search results. A missing `results` key yields `[]`; entries
    /// lacking a valid coordinate are skipped.
    public static func results(from data: Data) throws -> [GeocodingResult] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        return (response.results ?? []).compactMap { raw in
            guard let latitude = raw.latitude, let longitude = raw.longitude,
                  let coordinate = Coordinate(latitude: latitude, longitude: longitude)
            else { return nil }
            return GeocodingResult(id: raw.id, name: raw.name, admin1: raw.admin1,
                                   country: raw.country, coordinate: coordinate)
        }
    }

    private struct Response: Decodable {
        let results: [Raw]?
    }

    private struct Raw: Decodable {
        let id: Int
        let name: String
        let admin1: String?
        let country: String?
        let latitude: Double?
        let longitude: Double?
    }
}
