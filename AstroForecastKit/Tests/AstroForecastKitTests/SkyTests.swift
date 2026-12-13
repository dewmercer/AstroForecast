// AstroForecastKit/Tests/AstroForecastKitTests/SkyTests.swift
//
// Purpose:
//   Tests for "What's up": planets, deep-sky objects, meteor showers, lunar eclipses and the sky
//   cache.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Angular distance between two equatorial positions, in degrees.
/// - Parameters:
///   - a: One position.
///   - b: The other.
/// - Returns: The distance, degrees.
private func separation(_ a: Equatorial, _ b: Equatorial) -> Double {
    let r = { (d: Double) in d * .pi / 180 }
    let cosine = sin(r(a.declination)) * sin(r(b.declination))
        + cos(r(a.declination)) * cos(r(b.declination)) * cos(r(a.rightAscension - b.rightAscension))
    return acos(min(1, max(-1, cosine))) * 180 / .pi
}

/// An instant in UTC.
/// - Parameters:
///   - year: The year.
///   - month: The month.
///   - day: The day.
///   - hour: The hour; 0 by default.
///   - minute: The minute; 0 by default.
/// - Returns: The instant.
private func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

/// Tests for Planet.
struct PlanetTests {
    /// Apparent geocentric RA and Dec of date from JPL Horizons, 2026-12-10 00:00 and 2031-06-15 12:00 UT.
    private static let horizons: [(Planet, Date, Double, Double)] = [
        (.mercury, utc(2026, 12, 10), 243.71985, -20.76104), (.mercury, utc(2031, 6, 15, 12), 92.62034, 25.05328),
        (.venus, utc(2026, 12, 10), 212.51284, -10.52977), (.venus, utc(2031, 6, 15, 12), 131.79619, 19.92794),
        (.mars, utc(2026, 12, 10), 157.81509, 12.05720), (.mars, utc(2031, 6, 15, 12), 211.79890, -14.09756),
        (.jupiter, utc(2026, 12, 10), 149.51621, 13.29683), (.jupiter, utc(2031, 6, 15, 12), 263.59393, -22.83961),
        (.saturn, utc(2026, 12, 10), 8.29051, 0.80338), (.saturn, utc(2031, 6, 15, 12), 72.81763, 21.01113),
        (.uranus, utc(2026, 12, 10), 61.08240, 20.63176), (.uranus, utc(2031, 6, 15, 12), 82.46695, 23.36631),
        (.neptune, utc(2026, 12, 10), 2.03587, -0.63538), (.neptune, utc(2031, 6, 15, 12), 14.70182, 4.61633),
    ]

    /// Within a tenth of a degree of JPL: finer than rise times and altitudes to the degree need.
    @Test(arguments: horizons.indices)
    /// - Parameter index: The index of the JPL reference position.
    func positionsMatchJPL(_ index: Int) {
        let (planet, date, ra, dec) = Self.horizons[index]
        let position = Planets.equatorial(planet, julianDay: AstroMath.julianDay(date))
        #expect(separation(position, Equatorial(rightAscension: ra, declination: dec)) < 0.1, "\(planet) \(date)")
    }
}

/// Tests for Lunar Eclipse.
struct LunarEclipseTests {
    /// Partial and total lunar eclipses from NASA's catalogue (greatest eclipse, UT); penumbral ones are left out.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func findsKnownEclipses() throws {
        let eclipses = LunarEclipses.eclipses(in: DateInterval(start: utc(2025, 1, 1), end: utc(2029, 1, 1)))
        let expected: [(LunarEclipse.Kind, Date)] = [
            (.total, utc(2025, 3, 14, 6, 59)), (.total, utc(2025, 9, 7, 18, 12)),
            (.total, utc(2026, 3, 3, 11, 34)), (.partial, utc(2026, 8, 28, 4, 13)),
            (.partial, utc(2028, 1, 12, 4, 13)), (.partial, utc(2028, 7, 6, 18, 20)),
            (.total, utc(2028, 12, 31, 16, 52)),
        ]
        #expect(eclipses.count == expected.count)
        for (eclipse, (kind, greatest)) in zip(eclipses, expected) {
            #expect(eclipse.kind == kind)
            #expect(abs(eclipse.greatest.timeIntervalSince(greatest)) < 3 * 60, "\(eclipse.greatest) vs \(greatest)")
            #expect(eclipse.partialStart < eclipse.greatest && eclipse.greatest < eclipse.partialEnd)
            #expect((eclipse.totality != nil) == (kind == .total))
        }
    }
}

/// Tests for Meteor Shower.
struct MeteorShowerTests {
    /// Test: Geminids are active in mid december.
    @Test func geminidsAreActiveInMidDecember() {
        let active = MeteorShowers.active(onEvening: DateComponents(year: 2026, month: 12, day: 10))
        #expect(active.map(\.shower) == [.geminids])
        #expect(active.first?.peak == DateComponents(year: 2026, month: 12, day: 14))
        #expect(active.first?.shower.zenithalHourlyRate == 150)
    }

    /// The Quadrantids run across New Year: active on 30 December with their peak in the next year.
    @Test func quadrantidsWrapTheYear() {
        let active = MeteorShowers.active(onEvening: DateComponents(year: 2026, month: 12, day: 30))
        #expect(active.contains { $0.shower == .quadrantids && $0.peak == DateComponents(year: 2027, month: 1, day: 3) })
        let january = MeteorShowers.active(onEvening: DateComponents(year: 2027, month: 1, day: 2))
        #expect(january.contains { $0.shower == .quadrantids && $0.peak == DateComponents(year: 2027, month: 1, day: 3) })
    }

    /// Test: Nothing in early march.
    @Test func nothingInEarlyMarch() {
        #expect(MeteorShowers.active(onEvening: DateComponents(year: 2027, month: 3, day: 5)).isEmpty)
    }
}

/// Tests for Sky Tonight.
struct SkyTonightTests {
    /// London.
    private let london = Coordinate(latitude: 51.51, longitude: -0.13)!

    /// London's night window starting on an evening.
    /// - Parameters:
    ///   - year: The year.
    ///   - month: The month.
    ///   - day: The day.
    /// - Returns: The window.
    private func night(_ year: Int, _ month: Int, _ day: Int) -> NightWindow {
        let zone = TimeZone(identifier: "Europe/London")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        return NightCalendar.nights(containing: noon, count: 1, timeZone: zone, coordinate: london)[0]
    }

    /// 10 December 2026 from London: Mars, Jupiter and Saturn are up in the dark; Mercury is lost in the twilight.
    @Test func planetsUpOnADecemberNight() {
        let sky = SkyTonight.compute(window: night(2026, 12, 10), coordinate: london)
        let names = sky.planets.map(\.planet)
        #expect(names.contains(.jupiter) && names.contains(.saturn) && names.contains(.mars))
        #expect(!names.contains(.mercury))
        let jupiter = sky.planets.first { $0.planet == .jupiter }!
        #expect(jupiter.highestAltitude > 45 && jupiter.highestAltitude < 55)
        #expect(sky.showers.map(\.shower) == [.geminids])
        #expect(sky.lunarEclipse == nil)
        // Sorted by when each is highest.
        #expect(sky.planets.map(\.highestAt) == sky.planets.map(\.highestAt).sorted())
    }

    /// The total lunar eclipse of 7 September 2025 was seen from London as the Moon rose.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func lunarEclipseSeenFromThePlace() throws {
        let sky = SkyTonight.compute(window: night(2025, 9, 7), coordinate: london)
        let eclipse = try #require(sky.lunarEclipse)
        #expect(eclipse.kind == .total)
    }

    /// The 3 March 2026 eclipse happened in London's daytime: not listed.
    @Test func lunarEclipseBelowTheHorizonIsLeftOut() {
        #expect(SkyTonight.compute(window: night(2026, 3, 2), coordinate: london).lunarEclipse == nil)
        #expect(SkyTonight.compute(window: night(2026, 3, 3), coordinate: london).lunarEclipse == nil)
    }

    /// A December night in London: the Andromeda Galaxy and the Orion Nebula are up; a far-southern cluster isn't.
    /// At most ten objects, the brightest, in the order they are highest.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func deepSkyObjectsWellUpTonight() throws {
        let london = Coordinate(latitude: 51.5072, longitude: -0.1276)!
        let zone = TimeZone(identifier: "Europe/London")!
        let window = try #require(NightCalendar.nights(
            containing: Date(timeIntervalSince1970: 1_797_000_000), count: 1, timeZone: zone, coordinate: london).first)
        let sky = SkyTonight.compute(window: window, coordinate: london)
        let ids = sky.deepSky.map(\.object.id)
        #expect(ids.contains("M31") && ids.contains("M42") && ids.contains("M45"))
        #expect(!ids.contains("M7"))
        #expect(sky.deepSky.count <= SkyTonight.deepSkyLimit)
        let andromeda = try #require(sky.deepSky.first { $0.object.id == "M31" })
        // Transit altitude: 90 − 51.5 + 41.3.
        #expect(abs(andromeda.highestAltitude - 79.8) < 0.6)
        #expect(sky.deepSky.allSatisfy { $0.highestAltitude >= SkyTonight.deepSkyMinimumAltitude })
        #expect(sky.deepSky.map(\.highestAt) == sky.deepSky.map(\.highestAt).sorted())
        #expect(DeepSkyCatalog.objects.count >= 40)
        #expect(Set(DeepSkyCatalog.objects.map(\.id)).count == DeepSkyCatalog.objects.count)
    }

    /// A night's sky is computed once per night and place; the cache keeps the most recent nights only.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func skyCacheComputesEachNightOnce() throws {
        let london = Coordinate(latitude: 51.5072, longitude: -0.1276)!
        let paris = Coordinate(latitude: 48.8566, longitude: 2.3522)!
        let zone = TimeZone(identifier: "Europe/London")!
        let nights = NightCalendar.nights(containing: Date(timeIntervalSince1970: 1_797_000_000), count: 3,
                                          timeZone: zone, coordinate: london)
        let counter = Counter()
        let cache = SkyCache(capacity: 2) { window, coordinate in
            counter.increment()
            return SkyTonight.compute(window: window, coordinate: coordinate)
        }
        let first = cache.sky(window: nights[0], coordinate: london)
        #expect(first == SkyTonight.compute(window: nights[0], coordinate: london))
        _ = cache.sky(window: nights[0], coordinate: london)
        #expect(counter.value == 1)
        _ = cache.sky(window: nights[0], coordinate: paris)
        _ = cache.sky(window: nights[1], coordinate: london)  // evicts the oldest, London's first night
        #expect(counter.value == 3)
        _ = cache.sky(window: nights[0], coordinate: london)
        #expect(counter.value == 4)
    }
}

/// Counts calls from any thread.
private final class Counter: @unchecked Sendable {
    /// Guards `count`.
    private let lock = NSLock()
    /// The count.
    private var count = 0
    /// The count.
    var value: Int { lock.withLock { count } }
    /// Adds one.
    func increment() { lock.withLock { count += 1 } }
}
