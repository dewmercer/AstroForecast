import Testing
import Foundation
@testable import AstroForecastKit

private func hour(rh: Double, highCloud: Double = 0, visibility: Double? = nil) -> WeatherHour {
    var h = WeatherHour.fixture(jet: 10)
    for level in [PressureLevel.hPa850, .hPa700, .hPa500] { h.levels[level]?.relativeHumidity = rh }
    h.cloudCoverHigh = highCloud
    h.visibility = visibility
    return h
}

@Test func dryClearIsExcellent() {
    #expect(TransparencyModel.rating(hour(rh: 20), aerosolOpticalDepth: 0.05) == .excellent)
}

@Test func humidHazyIsPoor() {
    #expect(TransparencyModel.rating(hour(rh: 85), aerosolOpticalDepth: 0.4) <= .poor)
}

@Test func missingAODIgnored() {
    #expect(TransparencyModel.rating(hour(rh: 20), aerosolOpticalDepth: nil) == .excellent)
}

@Test func noPressureLevelsMeansNoHumidityPenalty() {
    var h = hour(rh: 90)
    h.levels = [:]
    #expect(TransparencyModel.rating(h, aerosolOpticalDepth: nil) == .excellent)
}
