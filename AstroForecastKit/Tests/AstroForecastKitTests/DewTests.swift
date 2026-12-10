import Testing
import Foundation
@testable import AstroForecastKit

private func hour(wind: Double) -> WeatherHour {
    var h = WeatherHour.fixture(jet: 10, temperature: 10)
    h.dewPoint = 8.5
    h.windSpeed10m = wind
    return h
}

@Test func dewRiskWhenSpreadSmallAndCalm() { #expect(DewModel.isRisk(hour(wind: 1))) }
@Test func noDewRiskWhenWindy() { #expect(!DewModel.isRisk(hour(wind: 5))) }
