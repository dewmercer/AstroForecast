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

    @Test func coordinatesRoundedToTwoPlaces() throws {
        let url = ForecastRequest.url(for: Coordinate(latitude: 51.507412, longitude: -0.127758)!)
        let query = try #require(url.query)
        #expect(query.contains("latitude=51.51&longitude=-0.13"))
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
