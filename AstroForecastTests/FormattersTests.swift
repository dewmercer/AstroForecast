import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

struct FormattersTests {
    private let gb = Locale(identifier: "en_GB")

    /// 21:00 UTC.
    private let nine = Date(timeIntervalSince1970: 21 * 3600)

    @Test func clockOverridesTheLocalesHourCycle() {
        let us = Locale(identifier: "en_US")
        #expect(isTwelveHourNine(Formatters.time(nine, in: .gmt, locale: ClockFormat.twelveHour.locale(gb))))
        #expect(Formatters.time(nine, in: .gmt, locale: ClockFormat.twentyFourHour.locale(us)) == "21:00")
        #expect(Formatters.hour(nine, in: .gmt, locale: ClockFormat.twentyFourHour.locale(us)) == "21")
        let window = DateInterval(start: nine, duration: 2 * 3600)
        #expect(!Formatters.compactInterval(window, in: .gmt, locale: ClockFormat.twentyFourHour.locale(us)).contains("PM"))
    }

    /// No choice follows the device; a choice changes the locale times are formatted with.
    @Test func displayClockFollowsItsFormat() {
        let clock = DisplayClock(base: gb)
        #expect(clock.locale == gb)
        #expect(Formatters.time(nine, in: .gmt, locale: clock.locale) == "21:00")
        clock.format = .twelveHour
        #expect(isTwelveHourNine(Formatters.time(nine, in: .gmt, locale: clock.locale)))
        clock.format = nil
        #expect(clock.locale == gb)
    }

    /// "09:00 pm", whatever space Foundation puts before the marker (usually U+202F).
    private func isTwelveHourNine(_ text: String) -> Bool {
        text.hasPrefix("09:00") && text.lowercased().hasSuffix("pm")
    }

    @Test func oneHourWindowIsShort() {
        #expect(Formatters.isShortWindow(DateInterval(start: Date(timeIntervalSince1970: 0), duration: 3600)))
    }

    @Test func twoHourWindowIsNotShort() {
        #expect(!Formatters.isShortWindow(DateInterval(start: Date(timeIntervalSince1970: 0), duration: 2 * 3600)))
    }

    @Test func windowJustUnderTwoHoursIsShort() {
        #expect(Formatters.isShortWindow(DateInterval(start: Date(timeIntervalSince1970: 0), duration: 2 * 3600 - 1)))
    }

    @Test func compactIntervalIsShortestForWholeHours() {
        let start = Date(timeIntervalSince1970: 1_798_761_600 + 5 * 3600)
        let window = DateInterval(start: start, duration: 3 * 3600)
        let us = Formatters.compactInterval(window, in: .gmt, locale: Locale(identifier: "en_US"))
        #expect(us.count <= 9)
        #expect(us.contains("5") && us.contains("8") && us.contains("AM"))
        #expect(!us.contains(":"))
        let gb = Formatters.compactInterval(window, in: .gmt, locale: Locale(identifier: "en_GB"))
        #expect(gb.contains("05") && gb.contains("08") && !gb.contains("AM"))
        let fr = Formatters.compactInterval(window, in: .gmt, locale: Locale(identifier: "fr_FR"))
        #expect(fr.contains("05") && fr.contains("08"))
        let off = DateInterval(start: start.addingTimeInterval(1800), duration: 3600)
        #expect(Formatters.compactInterval(off, in: .gmt, locale: Locale(identifier: "en_GB")).contains("05:30"))
    }

    @Test func bestWindowFlagsShortWindows() {
        let start = Date(timeIntervalSince1970: 3600)
        #expect(Formatters.bestWindow(DateInterval(start: start, duration: 3 * 3600), in: .gmt, locale: gb)
            == "Best window 01:00–04:00")
        #expect(Formatters.bestWindow(DateInterval(start: start, duration: 3600), in: .gmt, locale: gb)
            == "Best window 01:00–02:00 (1\u{00A0}h only)")
    }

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

    /// The jet stream follows the speed setting like surface wind: 50 m/s is about 97 knots.
    @Test func jetStreamFollowsSpeedSetting() {
        #expect(Formatters.speedValue(50, unit: .knots, locale: gb) == "97")
        #expect(Formatters.speed(50, unit: .knots, locale: gb) == "97 kn")
    }

    @Test func coordinateDecimal() throws {
        let coordinate = try #require(Coordinate(latitude: 51.5074, longitude: -0.1278))
        #expect(Formatters.coordinate(coordinate, format: .decimal, locale: gb) == "51.51°, -0.13°")
    }

    @Test func coordinateDegreesMinutesSeconds() throws {
        let coordinate = try #require(Coordinate(latitude: 51.5074, longitude: -0.1278))
        #expect(Formatters.coordinate(coordinate, format: .degreesMinutesSeconds, locale: gb) == "51°30′27″N, 0°07′40″W")
    }

    /// Seconds that round up to 60 carry into the minutes.
    @Test func coordinateDegreesMinutesSecondsCarries() throws {
        let coordinate = try #require(Coordinate(latitude: -33.99999, longitude: 151.0))
        #expect(Formatters.coordinate(coordinate, format: .degreesMinutesSeconds, locale: gb) == "34°00′00″S, 151°00′00″E")
    }

    @Test func speedConversion() {
        #expect(Formatters.speed(10, unit: .kilometersPerHour, locale: gb) == "36 km/h")
    }
}
