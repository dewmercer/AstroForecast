import Foundation
import Testing
@testable import AstroForecastKit

struct AirQualityTests {
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test func urlContainsRequiredParameters() throws {
        let url = AirQualityRequest.url(for: Coordinate(latitude: 51.51, longitude: -0.13)!)
        let query = try #require(url.query)
        #expect(url.host == "air-quality-api.open-meteo.com")
        #expect(query.contains("hourly=aerosol_optical_depth"))
        #expect(query.contains("forecast_days=5"))
        #expect(query.contains("timeformat=unixtime"))
        #expect(query.contains("timezone=auto"))
        #expect(query.contains("latitude=51.50&"))
    }

    /// To the 0.05° forecast grid (about 5 km).
    @Test func coordinatesRoundedToTheForecastGrid() throws {
        let url = AirQualityRequest.url(for: Coordinate(latitude: 51.507412, longitude: -0.127758)!)
        let query = try #require(url.query)
        #expect(query.contains("latitude=51.50&longitude=-0.15"))
    }

    @Test func tinyCoordinatesAvoidScientificNotation() throws {
        let url = AirQualityRequest.url(for: Coordinate(latitude: 0.00001, longitude: -0.00001)!)
        let query = try #require(url.query)
        #expect(query.contains("latitude=0.00&longitude=0.00&"))
        #expect(!query.lowercased().contains("e-"))
    }

    @Test func decodesAOD() throws {
        let aod = try AirQualityDecoder.aerosolOpticalDepth(from: fixture("air-quality-london"))
        #expect(!aod.isEmpty)
        #expect(aod.values.allSatisfy { $0 >= 0 })
    }

    @Test func skipsNulls() throws {
        let json = #"{"hourly":{"time":[0,3600,7200],"aerosol_optical_depth":[0.1,null,0.3]}}"#
        let aod = try AirQualityDecoder.aerosolOpticalDepth(from: Data(json.utf8))
        #expect(aod.count == 2)
        #expect(aod[Date(timeIntervalSince1970: 3600)] == nil)
    }
}
