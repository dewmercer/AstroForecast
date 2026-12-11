import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

struct SkyTextTests {
    private let gb = Locale(identifier: "en_GB")
    private let london = TimeZone(identifier: "Europe/London")!

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = london
        return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func planetLineGivesWhenItIsUpAndHowHigh() {
        let jupiter = PlanetVisibility(planet: .jupiter, visible: DateInterval(start: at(10, 21, 10), end: at(11, 6, 20)),
                                       highestAltitude: 51.6, highestAt: at(11, 4, 40))
        #expect(SkyText.planet(jupiter, timeZone: london, locale: gb) == "Jupiter · up 21:10–06:20 · highest 52° at 04:40")
    }

    @Test func deepSkyLineGivesItsKindAndHighestPoint() throws {
        let andromeda = try #require(DeepSkyCatalog.objects.first { $0.id == "M31" })
        let visible = DeepSkyVisibility(object: andromeda, highestAltitude: 79.6, highestAt: at(10, 19, 40))
        #expect(SkyText.deepSky(visible, timeZone: london, locale: gb) == "M31 · galaxy · highest 80° at 19:40")
    }

    @Test func showerLineGivesItsPeakAndRate() {
        let geminids = ActiveShower(shower: .geminids, peak: DateComponents(year: 2026, month: 12, day: 14))
        #expect(SkyText.shower(geminids, evening: DateComponents(year: 2026, month: 12, day: 10), locale: gb)
            == "Geminids · peak Mon 14 Dec · up to 150 an hour")
        #expect(SkyText.shower(geminids, evening: DateComponents(year: 2026, month: 12, day: 14), locale: gb)
            == "Geminids · peak tonight · up to 150 an hour")
    }

    @Test func eclipseLineGivesItsPhases() {
        let total = LunarEclipse(kind: .total, partialStart: at(7, 17, 27, month: 9), greatest: at(7, 19, 12, month: 9),
                                 partialEnd: at(7, 20, 56, month: 9),
                                 totality: DateInterval(start: at(7, 18, 31, month: 9), end: at(7, 19, 53, month: 9)))
        #expect(SkyText.eclipse(total, timeZone: london, locale: gb)
            == "Total lunar eclipse · 17:27–20:56 · totality 18:31–19:53")
        var partial = total
        partial.kind = .partial
        partial.totality = nil
        #expect(SkyText.eclipse(partial, timeZone: london, locale: gb) == "Partial lunar eclipse · 17:27–20:56")
    }
}
