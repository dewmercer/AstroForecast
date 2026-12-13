// AstroForecastKit/Tests/AstroForecastKitTests/WidgetLogicTests.swift
//
// Purpose:
//   Tests for widget place resolution, reload schedule and night deep links.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Widget Logic.
struct WidgetLogicTests {
    // MARK: Place resolution

    /// A saved place.
    private let a = Place(name: "A", coordinate: Coordinate(latitude: 51, longitude: 0)!)
    /// Another saved place.
    private let b = Place(name: "B", coordinate: Coordinate(latitude: 40, longitude: 3)!)
    /// The current-location place.
    private let here = Place(name: "Here", coordinate: Coordinate(latitude: 10, longitude: 10)!, isCurrentLocation: true)

    /// Test: Resolve same as app.
    @Test func resolveSameAsApp() {
        #expect(WidgetPlace.resolve(.sameAsApp, current: here, saved: [a, b], appSelected: b.id) == b)
        #expect(WidgetPlace.resolve(.sameAsApp, current: here, saved: [a, b], appSelected: here.id) == here)
        #expect(WidgetPlace.resolve(.sameAsApp, current: here, saved: [a, b], appSelected: nil) == here)
        #expect(WidgetPlace.resolve(.sameAsApp, current: nil, saved: [a, b], appSelected: UUID()) == a)
    }

    /// Test: Resolve falls back when saved deleted.
    @Test func resolveFallsBackWhenSavedDeleted() {
        #expect(WidgetPlace.resolve(.saved(b.id), current: here, saved: [a, b], appSelected: nil) == b)
        #expect(WidgetPlace.resolve(.saved(UUID()), current: here, saved: [a, b], appSelected: a.id) == a)
        #expect(WidgetPlace.resolve(.saved(UUID()), current: nil, saved: [a, b], appSelected: nil) == a)
    }

    /// Test: Resolve current without fix uses first saved.
    @Test func resolveCurrentWithoutFixUsesFirstSaved() {
        #expect(WidgetPlace.resolve(.currentLocation, current: here, saved: [a], appSelected: a.id) == here)
        #expect(WidgetPlace.resolve(.currentLocation, current: nil, saved: [a, b], appSelected: b.id) == a)
    }

    /// Test: Resolve no places is nil.
    @Test func resolveNoPlacesIsNil() {
        for choice in [WidgetPlaceChoice.sameAsApp, .currentLocation, .saved(UUID())] {
            #expect(WidgetPlace.resolve(choice, current: nil, saved: [], appSelected: nil) == nil)
        }
    }

    // MARK: Fixtures

    /// - Parameter zone: A time zone.
    /// - Returns: A Gregorian calendar in it.
    private func calendar(_ zone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    /// An instant from local parts.
    /// - Parameters:
    ///   - zone: The time zone.
    ///   - y: The year.
    ///   - m: The month.
    ///   - d: The day.
    ///   - h: The hour.
    ///   - min: The minute; 0 by default.
    /// - Returns: The instant.
    private func local(_ zone: TimeZone, _ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        calendar(zone).date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    /// - Parameter time: The hour's start.
    /// - Returns: A placeholder scored hour.
    private func hour(_ time: Date) -> HourForecast {
        let weather = WeatherHour(time: time, temperature: 10, dewPoint: 5, relativeHumidity: 50,
                                  windSpeed10m: 2, windGusts10m: 4, visibility: nil, cloudCover: 0,
                                  cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:])
        let seeing = SeeingEstimate(rating: .good, arcseconds: 1...2, jetStreamSpeed: nil, maxShear: nil)
        let score = Score(rating: .good, limitingFactor: .none)
        return HourForecast(time: time, weather: weather, seeing: seeing, transparency: .good, dewRisk: false,
                            sunAltitude: -30, moonAltitude: -10, moonIllumination: 0,
                            planetary: score, deepSky: score)
    }

    /// A night starting at local noon on the given day, with dark hours from `first` to `last` (local hours,
    /// `last` may be on the next day: pass hour offsets from noon).
    /// - Parameters:
    ///   - zone: The time zone.
    ///   - y: The evening's year.
    ///   - m: Its month.
    ///   - d: Its day.
    ///   - darkFrom: The first dark hour's offset from noon, or nil for no dark hours.
    ///   - darkTo: The last dark hour's offset from noon.
    /// - Returns: The night.
    private func night(_ zone: TimeZone, _ y: Int, _ m: Int, _ d: Int, darkFrom: Int?, darkTo: Int = 0) -> NightForecast {
        let start = local(zone, y, m, d, 12)
        let end = calendar(zone).date(byAdding: .day, value: 1, to: start)!
        let window = NightWindow(eveningDate: DateComponents(year: y, month: m, day: d), start: start, end: end,
                                 timeZone: zone, darkness: darkFrom == nil ? .none : .astronomical,
                                 darkInterval: nil, darkHours: [])
        var hours: [HourForecast] = []
        if let darkFrom {
            // darkFrom is hours after noon of the first day; darkTo is hours after noon, inclusive.
            hours = (darkFrom...darkTo).map { hour(start.addingTimeInterval(Double($0) * 3600)) }
        }
        let score = NightScore(rating: .good, window: nil, limitingFactor: .none)
        return NightForecast(window: window, hours: hours, planetary: score, deepSky: score,
                             confidence: .normal, seeingConfidence: .normal, moonIlluminationAtMidnight: 0,
                             moon: MoonNight(isUpAtStart: false, events: [], illumination: nil))
    }

    // MARK: Schedule

    /// Test: Schedule hourly through the night.
    @Test func scheduleHourlyThroughTheNight() {
        let london = TimeZone(identifier: "Europe/London")!
        // Dark 18:00 to 06:00 (last hour 05:00, dawn 06:00): offsets 6...17 from noon.
        let n = night(london, 2026, 12, 10, darkFrom: 6, darkTo: 17)
        let now = local(london, 2026, 12, 10, 15)
        let dates = WidgetSchedule.reloadDates(after: now, night: n, timeZone: london)
        let c = calendar(london)
        // Hourly from 16:00 (dusk 18:00 - 2 h) through 06:00, then 09:00 and noon.
        var expected = (16...23).map { local(london, 2026, 12, 10, $0) }
        expected += (0...6).map { local(london, 2026, 12, 11, $0) }
        expected += [local(london, 2026, 12, 11, 9), local(london, 2026, 12, 11, 12)]
        #expect(dates == expected)
        #expect(dates == dates.sorted())
        #expect(c.component(.hour, from: dates.last!) == 12)
    }

    /// Test: Schedule three hourly by day.
    @Test func scheduleThreeHourlyByDay() {
        let london = TimeZone(identifier: "Europe/London")!
        let n = night(london, 2026, 12, 10, darkFrom: 6, darkTo: 17)
        let now = local(london, 2026, 12, 10, 8)
        let dates = WidgetSchedule.reloadDates(after: now, night: n, timeZone: london)
        #expect(dates == [local(london, 2026, 12, 10, 9), local(london, 2026, 12, 10, 12)])
    }

    /// Test: Schedule uses place zone.
    @Test func scheduleUsesPlaceZone() {
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        let n = night(sydney, 2026, 12, 10, darkFrom: 9, darkTo: 16)
        let now = local(sydney, 2026, 12, 10, 13)
        let dates = WidgetSchedule.reloadDates(after: now, night: n, timeZone: sydney)
        let utc = TimeZone(identifier: "UTC")!
        #expect(dates.last == local(sydney, 2026, 12, 11, 12))
        #expect(calendar(sydney).component(.hour, from: dates.last!) == 12)
        #expect(calendar(utc).component(.hour, from: dates.last!) != 12)
        // 19:00 Sydney (dusk 21:00 - 2 h) is on the hourly band.
        #expect(dates.contains(local(sydney, 2026, 12, 10, 19)))
        #expect(dates.contains(local(sydney, 2026, 12, 10, 20)))
    }

    /// Test: Schedule midnight sun has no night hourly.
    @Test func scheduleMidnightSunHasNoNightHourly() {
        let tromso = TimeZone(identifier: "Europe/Oslo")!
        let n = night(tromso, 2026, 6, 20, darkFrom: nil)
        let now = local(tromso, 2026, 6, 20, 15)
        let dates = WidgetSchedule.reloadDates(after: now, night: n, timeZone: tromso)
        let expected = [18, 21].map { local(tromso, 2026, 6, 20, $0) }
            + [0, 3, 6, 9, 12].map { local(tromso, 2026, 6, 21, $0) }
        #expect(dates == expected)
    }

    /// Test: Schedule during the night runs to dawn then three hourly.
    @Test func scheduleDuringTheNightRunsToDawnThenThreeHourly() {
        let london = TimeZone(identifier: "Europe/London")!
        let n = night(london, 2026, 12, 10, darkFrom: 6, darkTo: 17)
        let now = local(london, 2026, 12, 11, 2, 30)
        let dates = WidgetSchedule.reloadDates(after: now, night: n, timeZone: london)
        let expected = [3, 4, 5, 6, 9, 12].map { local(london, 2026, 12, 11, $0) }
        #expect(dates == expected)
    }

    // MARK: Deep link

    /// Test: Link round trips.
    @Test func linkRoundTrips() {
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        let link = NightLink(placeID: UUID(), nightStart: local(sydney, 2026, 12, 11, 12), timeZone: sydney)
        #expect(NightLink(url: link.url) == link)
        #expect(link.url.absoluteString.hasPrefix("astroforecast://night?"))
        #expect(link.url.absoluteString.hasSuffix("date=2026-12-11"))
    }

    /// Test: Link date in place zone.
    @Test func linkDateInPlaceZone() {
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        let start = local(sydney, 2026, 12, 11, 12)   // 01:00 UTC on the 11th... still the 11th in UTC
        let link = NightLink(placeID: UUID(), nightStart: start, timeZone: sydney)
        #expect(link.date.day == 11)
        // Sydney 05:00 on the 11th is 18:00 UTC on the 10th: the zone, not the device, decides.
        let early = NightLink(placeID: UUID(), nightStart: local(sydney, 2026, 12, 11, 5), timeZone: sydney)
        #expect(early.date.day == 11)
        let n = night(sydney, 2026, 12, 11, darkFrom: 9, darkTo: 16)
        #expect(link.matches(n, timeZone: sydney))
        #expect(!NightLink(placeID: link.placeID, nightStart: local(sydney, 2026, 12, 12, 12), timeZone: sydney)
            .matches(n, timeZone: sydney))
    }

    /// Test: Link rejects junk.
    @Test func linkRejectsJunk() {
        let id = UUID().uuidString
        #expect(NightLink(url: URL(string: "https://night?place=\(id)&date=2026-12-11")!) == nil)
        #expect(NightLink(url: URL(string: "astroforecast://night?date=2026-12-11")!) == nil)
        #expect(NightLink(url: URL(string: "astroforecast://night?place=nope&date=2026-12-11")!) == nil)
        #expect(NightLink(url: URL(string: "astroforecast://night?place=\(id)&date=2026-13-40")!) == nil)
        #expect(NightLink(url: URL(string: "astroforecast://night?place=\(id)&date=2026-02-30")!) == nil)
        #expect(NightLink(url: URL(string: "astroforecast://night?place=\(id)&date=tomorrow")!) == nil)
        #expect(NightLink(url: URL(string: "astroforecast://night?place=\(id)")!) == nil)
    }
}
