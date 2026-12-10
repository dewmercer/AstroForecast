import Foundation
import Testing
@testable import AstroForecast

struct FormattersTests {
    private let gb = Locale(identifier: "en_GB")

    @Test func zoneLabelHiddenForDeviceZone() {
        let device = TimeZone(identifier: "Europe/London")!
        #expect(Formatters.zoneLabelIfDifferent(device, device: device) == nil)
    }

    @Test func zoneLabelShownForOtherZone() {
        let label = Formatters.zoneLabelIfDifferent(
            TimeZone(identifier: "Asia/Tokyo")!, device: TimeZone(identifier: "Europe/London")!
        )
        #expect(label?.isEmpty == false)
    }

    @Test func timeUsesPlaceZone() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let date = try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 21)))
        #expect(Formatters.time(date, in: TimeZone(identifier: "Asia/Tokyo")!, locale: gb) == "06:00")
    }

    @Test func unitLabelsUseAbbreviatedSymbols() {
        #expect(Formatters.unitName(UnitSpeed.milesPerHour) == "mph")
        #expect(Formatters.unitName(UnitSpeed.kilometersPerHour) == "km/h")
        #expect(Formatters.unitName(UnitSpeed.metersPerSecond) == "m/s")
        #expect(Formatters.unitName(UnitSpeed.knots) == "kn")
        #expect(Formatters.unitName(UnitTemperature.celsius) == "°C")
    }

    /// The grid's jet row is km/h regardless of locale (R17).
    @Test func jetStreamGridIsKilometersPerHour() {
        let us = Locale(identifier: "en_US")
        #expect(Formatters.unitName(Formatters.jetStreamUnit) == "km/h")
        #expect(Formatters.speedValue(50, unit: Formatters.jetStreamUnit, locale: us) == "180")
        #expect(Formatters.defaultSpeedUnit(for: us) == .milesPerHour)  // surface wind still follows the locale
    }

    @Test func speedConversion() {
        #expect(Formatters.speed(10, unit: .kilometersPerHour, locale: gb) == "36 km/h")
    }
}
