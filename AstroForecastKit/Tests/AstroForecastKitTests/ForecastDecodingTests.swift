import Foundation
import Testing
@testable import AstroForecastKit

struct ForecastDecodingTests {
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test func urlContainsRequiredParameters() throws {
        let url = ForecastRequest.url(for: Coordinate(latitude: 51.51, longitude: -0.13)!)
        let query = try #require(url.query)
        #expect(query.contains("timezone=auto"))
        #expect(query.contains("forecast_days=8"))
        #expect(query.contains("timeformat=unixtime"))
        #expect(query.contains("wind_speed_unit=ms"))
        #expect(query.contains("wind_speed_250hPa"))
    }

    /// To the 0.05° forecast grid (about 5 km).
    @Test func coordinatesRoundedToTheForecastGrid() throws {
        let url = ForecastRequest.url(for: Coordinate(latitude: 51.507412, longitude: -0.127758)!)
        let query = try #require(url.query)
        #expect(query.contains("latitude=51.50&longitude=-0.15"))
    }

    @Test func tinyCoordinatesAvoidScientificNotation() throws {
        let url = ForecastRequest.url(for: Coordinate(latitude: 0.00001, longitude: -0.00001)!)
        let query = try #require(url.query)
        #expect(query.contains("latitude=0.00&longitude=0.00&"))
        #expect(!query.lowercased().contains("e-"))
    }

    @Test func decodesLondonFixture() throws {
        let forecast = try OpenMeteoDecoder.forecast(from: fixture("forecast-london"))
        #expect(forecast.timeZone.identifier == "Europe/London")
        #expect(forecast.hours.count >= 180)
        #expect(forecast.hours[0].levels.count == 8)
        for (a, b) in zip(forecast.hours, forecast.hours.dropFirst()) {
            #expect(a.time < b.time)
        }
    }

    @Test func bestMatchAsksForNoModel() throws {
        let url = ForecastRequest.url(for: Coordinate(latitude: 51.51, longitude: -0.13)!, model: .bestMatch)
        #expect(!(try #require(url.query)).contains("models="))
    }

    /// Another model is asked for alongside best match, which fills its gaps.
    @Test func otherModelAlsoAsksForBestMatch() throws {
        let url = ForecastRequest.url(for: Coordinate(latitude: 51.51, longitude: -0.13)!, model: .gfs)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "models" }?.value == "gfs_seamless,best_match")
    }

    /// Two hours from a two-model response: the chosen model's values win, its nulls come from best match,
    /// and an hour the chosen model lacks entirely is still built from best match.
    @Test func chosenModelValuesWinAndBestMatchFillsGaps() throws {
        func column(_ name: String, _ gfs: [Double?], _ best: [Double?]) -> String {
            func list(_ values: [Double?]) -> String { values.map { $0.map { "\($0)" } ?? "null" }.joined(separator: ",") }
            return "\"\(name)_gfs_seamless\":[\(list(gfs))],\"\(name)_best_match\":[\(list(best))]"
        }
        let json = """
        {"timezone":"Europe/London","hourly":{"time":[1800000000,1800003600],
        \(column("temperature_2m", [5, nil], [4, 3])),
        \(column("dew_point_2m", [1, nil], [0, 0])),
        \(column("cloud_cover", [20, nil], [90, 80])),
        \(column("visibility", [nil, nil], [24000, 30000])),
        \(column("wind_speed_250hPa", [40, nil], [30, 31])),
        \(column("wind_direction_250hPa", [270, nil], [260, 261])),
        \(column("temperature_250hPa", [-50, nil], [-51, -52])),
        \(column("relative_humidity_250hPa", [nil, nil], [40, 41])),
        \(column("geopotential_height_250hPa", [10400, nil], [10390, 10391]))}}
        """
        let forecast = try OpenMeteoDecoder.forecast(from: Data(json.utf8), model: .gfs)
        #expect(forecast.hours.count == 2)
        let first = forecast.hours[0]
        #expect(first.temperature == 5)
        #expect(first.cloudCover == 20)
        #expect(first.visibility == 24000)
        #expect(first.levels[.hPa250]?.windSpeed == 40)
        #expect(first.levels[.hPa250]?.relativeHumidity == 40)
        #expect(forecast.hours[1].temperature == 3)
        #expect(forecast.hours[1].cloudCover == 80)
    }

    @Test func everyModelHasAnOpenMeteoIdentifier() {
        #expect(WeatherModel.bestMatch.rawValue == "best_match")
        #expect(Set(WeatherModel.allCases.map(\.rawValue)).count == WeatherModel.allCases.count)
        #expect(WeatherModel(rawValue: "ecmwf_ifs025") == .ecmwf)
    }

    @Test func dropsHoursWithNullCoreValues() throws {
        let forecast = try OpenMeteoDecoder.forecast(from: fixture("forecast-nulls"))
        #expect(forecast.hours.count == 2)
    }

    @Test func omitsLevelWithNulls() throws {
        let forecast = try OpenMeteoDecoder.forecast(from: fixture("forecast-nulls"))
        let last = try #require(forecast.hours.last)
        #expect(last.levels[.hPa250] == nil)
        #expect(last.levels[.hPa200] != nil)
    }

    @Test func forecastRoundTripsThroughCodable() throws {
        let forecast = try OpenMeteoDecoder.forecast(from: fixture("forecast-nulls"))
        let data = try JSONEncoder().encode(forecast)
        #expect(try JSONDecoder().decode(WeatherForecast.self, from: data) == forecast)
    }
}
