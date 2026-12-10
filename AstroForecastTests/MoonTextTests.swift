import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

struct MoonTextTests {
    private let gb = Locale(identifier: "en_GB")
    private let utc = TimeZone(identifier: "UTC")!

    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// Dark from 18:00 on the 9th to 06:00 on the 10th (UTC).
    private var dark: DateInterval { DateInterval(start: time(9, 18), end: time(10, 6)) }

    private func moon(up: Bool, _ events: [(MoonEvent.Kind, Date)], lit: Double? = 0.78) -> MoonNight {
        MoonNight(isUpAtStart: up, events: events.map { MoonEvent(kind: $0.0, time: $0.1) }, illumination: lit)
    }

    // MARK: Night detail

    @Test func detailListsRiseAndSet() {
        let night = moon(up: false, [(.rise, time(9, 21, 40)), (.set, time(10, 9, 12))])
        #expect(MoonText.detail(night, timeZone: utc, locale: gb) == "Moon 78% · rises 21:40 · sets 09:12")
    }

    @Test func detailUpAllNight() {
        #expect(MoonText.detail(moon(up: true, [], lit: 0.12), timeZone: utc, locale: gb) == "Moon 12% · up all night")
    }

    @Test func detailDownAllNight() {
        #expect(MoonText.detail(moon(up: false, [], lit: nil), timeZone: utc, locale: gb) == "Moon below horizon all night")
    }

    @Test func detailUsesTheDisplayZone() {
        let night = moon(up: true, [(.set, time(9, 23, 30))])
        #expect(MoonText.detail(night, timeZone: TimeZone(identifier: "Asia/Tokyo")!, locale: gb) == "Moon 78% · sets 08:30")
    }

    // MARK: Tonight card

    @Test func tonightShowsTheNextEventAfterDusk() {
        let night = moon(up: true, [(.set, time(10, 1, 12)), (.rise, time(10, 11, 0))])
        #expect(MoonText.tonight(night, dark: dark, timeZone: utc, locale: gb) == "Moon 78% · sets 01:12")
    }

    @Test func tonightShowsARiseDuringTheDark() {
        let night = moon(up: false, [(.set, time(9, 14, 0)), (.rise, time(9, 22, 5))], lit: 0.5)
        #expect(MoonText.tonight(night, dark: dark, timeZone: utc, locale: gb) == "Moon 50% · rises 22:05")
    }

    @Test func tonightUpThroughTheDark() {
        let night = moon(up: false, [(.rise, time(9, 15, 0))], lit: 0.99)
        #expect(MoonText.tonight(night, dark: dark, timeZone: utc, locale: gb) == "Moon 99% · up all night")
    }

    @Test func tonightHiddenWhenTheMoonIsDownWhileDark() {
        let night = moon(up: true, [(.set, time(9, 16, 0)), (.rise, time(10, 8, 0))])
        #expect(MoonText.tonight(night, dark: dark, timeZone: utc, locale: gb) == nil)
        #expect(MoonText.tonight(moon(up: false, [], lit: nil), dark: dark, timeZone: utc, locale: gb) == nil)
    }

    @Test func tonightHiddenWithoutDarkness() {
        #expect(MoonText.tonight(moon(up: true, []), dark: nil, timeZone: utc, locale: gb) == nil)
    }
}
