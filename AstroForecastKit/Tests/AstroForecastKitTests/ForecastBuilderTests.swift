// AstroForecastKit/Tests/AstroForecastKitTests/ForecastBuilderTests.swift
//
// Purpose:
//   Tests for building scored nights from a forecast: dark hours, windows, confidence, limiting
//   factors and caps.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Forecast Builder.
struct ForecastBuilderTests {
    /// London.
    private let london = Coordinate(latitude: 51.51, longitude: -0.13)!

    /// Reads a JSON fixture bundled with the tests.
    /// - Parameter name: The fixture's file name, without the extension.
    /// - Returns: The file's contents.
    /// - Throws: An error when the fixture file is missing or unreadable.
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    /// The recorded London forecast and the time it was fetched.
    /// - Returns: The bundle and a "now" during its first afternoon.
    /// - Throws: An error when the fixture can't be read or decoded.
    private func londonBundle() throws -> (ForecastBundle, Date) {
        let weather = try OpenMeteoDecoder.forecast(from: fixture("forecast-london"))
        let aerosol = try AirQualityDecoder.aerosolOpticalDepth(from: fixture("air-quality-london"))
        let first = weather.hours[0].time
        return (ForecastBundle(weather: weather, aerosol: aerosol, fetchedAt: first), first.addingTimeInterval(15 * 3600))
    }

    /// Test: Builds seven nights.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func buildsSevenNights() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        #expect(nights.count == 7)
        #expect(nights.contains { !$0.hours.isEmpty })
    }

    /// Test: Hours are dark hours only.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func hoursAreDarkHoursOnly() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        for night in nights {
            for hour in night.hours {
                #expect(hour.sunAltitude < 0)
                #expect(night.window.darkHours.contains(hour.time))
            }
        }
    }

    /// A planetary window better than Bad never includes an hour with the Sun at or above −3°,
    /// so it cannot run on past the hour in which the Sun climbs above −3° at dawn.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func planetaryWindowStopsBeforeBrightTwilight() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        var checked = 0
        for night in nights {
            guard let window = night.planetary.window, night.planetary.rating > .bad else { continue }
            checked += 1
            for hour in night.hours where hour.time >= window.start && hour.time < window.end {
                #expect(hour.sunAltitude < -3, "Window \(window) includes \(hour.time), Sun \(hour.sunAltitude)°")
            }
        }
        #expect(checked > 0)
    }

    /// Test: Each night has its moon rise and set.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func eachNightHasItsMoonRiseAndSet() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        for night in nights {
            let interval = DateInterval(start: night.window.start, end: night.window.end)
            #expect(night.moon == Lunar.riseAndSet(in: interval, coordinate: london))
        }
        #expect(nights.contains { !$0.moon.events.isEmpty })
    }

    /// Test: Confidence bands.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func confidenceBands() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        #expect(nights.map(\.confidence) == [.normal, .normal, .normal, .low, .low, .low, .low])
        #expect(nights.map(\.seeingConfidence) == [.normal, .normal, .low, .low, .low, .low, .low])
    }

    /// Test: A Bad night whose clearest hour is held back by something other than cloud names that factor,
    /// not the cloud of the other hours.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func limitingFactorComesFromTheClearestHours() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let seeing = SeeingEstimate(rating: .bad, arcseconds: 3...4, jetStreamSpeed: nil, maxShear: nil)
        /// A Bad hour with this cloud and limiting factor.
        /// - Parameters:
        ///   - offset: Hours after the first hour.
        ///   - cloud: Total cloud, percent (0 to 100).
        ///   - factor: What limits its scores.
        /// - Returns: The hour.
        func hour(_ offset: Double, cloud: Double, _ factor: LimitingFactor) -> HourForecast {
            let weather = WeatherHour(time: t0.addingTimeInterval(offset * 3600), temperature: 5, dewPoint: 0,
                                      relativeHumidity: 50, windSpeed10m: 1, windGusts10m: 2, visibility: nil,
                                      cloudCover: cloud, cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:])
            let score = Score(rating: .bad, limitingFactor: factor)
            return HourForecast(time: weather.time, weather: weather, seeing: seeing, transparency: .good,
                                dewRisk: false, sunAltitude: -30, moonAltitude: -10, moonIllumination: 0,
                                planetary: score, deepSky: score)
        }
        let hours = [hour(0, cloud: 100, .cloud(percent: 100)), hour(1, cloud: 0, .jetStream(metersPerSecond: 40)),
                     hour(2, cloud: 100, .cloud(percent: 100))]
        let score = ForecastBuilder.nightScore(hours, \.planetary)
        #expect(score.rating == .bad)
        #expect(score.limitingFactor == .jetStream(metersPerSecond: 40))
    }

    /// Test: Limiting factor ignores hour at window end.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func limitingFactorIgnoresHourAtWindowEnd() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let weather = WeatherHour(time: t0, temperature: 5, dewPoint: 0, relativeHumidity: 50,
                                  windSpeed10m: 1, windGusts10m: 2, visibility: nil, cloudCover: 0,
                                  cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:])
        let seeing = SeeingEstimate(rating: .good, arcseconds: 1...2, jetStreamSpeed: nil, maxShear: nil)
        /// An hour with this rating and limiting factor.
        /// - Parameters:
        ///   - offset: Hours after the first hour.
        ///   - rating: Both of its ratings.
        ///   - factor: What limits its scores.
        /// - Returns: The hour.
        func hour(_ offset: Double, _ rating: Rating, _ factor: LimitingFactor) -> HourForecast {
            let score = Score(rating: rating, limitingFactor: factor)
            return HourForecast(time: t0.addingTimeInterval(offset * 3600), weather: weather, seeing: seeing,
                                transparency: .good, dewRisk: false, sunAltitude: -30, moonAltitude: -10,
                                moonIllumination: 0, planetary: score, deepSky: score)
        }
        // Window is hours 0-1 (tie, earliest factor wins); hour 2 sits exactly at the window's end.
        let hours = [hour(0, .good, .seeing), hour(1, .good, .transparency), hour(2, .poor, .transparency)]
        let score = ForecastBuilder.nightScore(hours, \.planetary)
        #expect(score.window == DateInterval(start: t0, duration: 7200))
        #expect(score.limitingFactor == .seeing)
    }

    /// Two cloudless, calm London days with no AOD, from noon on 23 December 2026.
    /// - Returns: The bundle and "now".
    private func clearBundle() -> (ForecastBundle, Date) {
        let zone = TimeZone(identifier: "Europe/London")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!
        let hours = (0..<48).map { offset in
            WeatherHour(time: start.addingTimeInterval(Double(offset) * 3600), temperature: 5, dewPoint: -5,
                        relativeHumidity: 50, windSpeed10m: 1, windGusts10m: 2, visibility: 30000,
                        cloudCover: 0, cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:])
        }
        let bundle = ForecastBundle(weather: WeatherForecast(timeZone: zone, hours: hours), aerosol: [:], fetchedAt: start)
        return (bundle, start.addingTimeInterval(3 * 3600))
    }

    /// The place's Bortle class caps every hour's deep-sky score, and names the night's limit; planetary is untouched.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func bortleCapsTheNight() throws {
        // Full Moon that night: ignore it, so only the sky glow can limit deep sky.
        let (clear, now) = clearBundle()
        let dark = try #require(ForecastBuilder.build(
            clear, coordinate: london, now: now, options: ScoringOptions(ignoreMoon: true)
        ).first)
        let city = try #require(ForecastBuilder.build(
            clear, coordinate: london, now: now, options: ScoringOptions(ignoreMoon: true, bortle: 8)
        ).first)
        #expect(dark.deepSky.rating > .poor)
        #expect(city.deepSky.rating == .poor)
        #expect(city.deepSky.limitingFactor == .lightPollution(bortle: 8))
        #expect(city.hours.allSatisfy { $0.deepSky.rating <= .poor })
        #expect(city.planetary == dark.planetary)
    }

    /// A smoky, cloudless night: the hour's AOD is kept for the grid, every hour is capped at Bad,
    /// and the night names smoke at its thickest, though each hour's AOD differs a little.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func smokeLimitsTheNight() throws {
        let (clear, now) = clearBundle()
        var aerosol: [Date: Double] = [:]
        for (index, time) in clear.weather.hours.map(\.time).enumerated() {
            aerosol[time] = [1.5, 1.6, 1.7][index % 3]
        }
        let smoky = ForecastBundle(weather: clear.weather, aerosol: aerosol, fetchedAt: clear.fetchedAt)
        for options in [ScoringOptions(), ScoringOptions(ignoreMoon: true)] {
            let night = try #require(ForecastBuilder.build(smoky, coordinate: london, now: now, options: options).first)
            #expect(night.hours.count > 3)
            for hour in night.hours {
                #expect(hour.aerosolOpticalDepth == smoky.aerosol[hour.time])
                #expect(hour.deepSky.rating == .bad)
                #expect(hour.planetary.rating <= .poor)
            }
            #expect(night.deepSky.rating == .bad)
            #expect(night.deepSky.limitingFactor == .haze(opticalDepth: 1.7))
        }
    }

    /// Without AOD data the scores are what they were before the smoke caps.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func missingAODLeavesScoresUnchanged() throws {
        let (clear, now) = clearBundle()
        let night = try #require(ForecastBuilder.build(clear, coordinate: london, now: now).first)
        #expect(!night.hours.isEmpty)
        for hour in night.hours {
            #expect(hour.aerosolOpticalDepth == nil)
            let darkness = Scoring.darkness(sunAltitude: hour.sunAltitude, moonAltitude: hour.moonAltitude,
                                            moonIllumination: hour.moonIllumination)
            #expect(hour.deepSky == Scoring.deepSky(cloud: hour.weather.cloudCover, transparency: hour.transparency,
                                                    darkness: darkness))
            #expect(hour.planetary == Scoring.planetary(cloud: hour.weather.cloudCover, sunAltitude: hour.sunAltitude,
                                                        seeing: hour.seeing, transparency: hour.transparency))
            if case .haze = hour.deepSky.limitingFactor { Issue.record("Haze without AOD at \(hour.time)") }
            if case .haze = hour.planetary.limitingFactor { Issue.record("Haze without AOD at \(hour.time)") }
        }
    }

    /// An hour with a given deep-sky rating and limiting factor.
    /// - Parameters:
    ///   - offset: Hours after the base time.
    ///   - factor: The limiting factor.
    ///   - rating: The rating; Poor by default.
    /// - Returns: The hour.
    private func reasonHour(_ offset: Double, _ factor: LimitingFactor, rating: Rating = .poor) -> HourForecast {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let weather = WeatherHour(time: t0, temperature: 5, dewPoint: 0, relativeHumidity: 50,
                                  windSpeed10m: 1, windGusts10m: 2, visibility: nil, cloudCover: 0,
                                  cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:])
        let seeing = SeeingEstimate(rating: .good, arcseconds: 1...2, jetStreamSpeed: nil, maxShear: nil)
        let score = Score(rating: rating, limitingFactor: factor)
        return HourForecast(time: t0.addingTimeInterval(offset * 3600), weather: weather, seeing: seeing,
                            transparency: .good, dewRisk: false, sunAltitude: -30, moonAltitude: -10,
                            moonIllumination: 0, planetary: score, deepSky: score)
    }

    /// Hour-to-hour differences in a factor's value don't split its count.
    @Test func nightReasonCountsAFactorAcrossValues() {
        let hours = [reasonHour(0, .moon(illuminationPercent: 50)), reasonHour(1, .haze(opticalDepth: 0.6)),
                     reasonHour(2, .haze(opticalDepth: 0.7)), reasonHour(3, .moon(illuminationPercent: 50)),
                     reasonHour(4, .haze(opticalDepth: 0.8))]
        guard case .haze = ForecastBuilder.nightScore(hours, \.deepSky).limitingFactor else {
            Issue.record("Expected smoke to be the night's reason")
            return
        }
    }

    /// The night's reason carries the winning kind's most severe value in the best window, so a Poor
    /// night never reads "Cloud 25%".
    @Test func nightReasonShowsTheMostSevereValue() {
        /// The reason of a night whose hours have these factors.
        /// - Parameter factors: Each hour's limiting factor, earliest first.
        /// - Returns: The night's limiting factor.
        func reason(_ factors: [LimitingFactor]) -> LimitingFactor {
            ForecastBuilder.nightScore(factors.enumerated().map { reasonHour(Double($0), $1) }, \.deepSky).limitingFactor
        }
        #expect(reason([.cloud(percent: 25), .cloud(percent: 62), .cloud(percent: 51)]) == .cloud(percent: 62))
        #expect(reason([.haze(opticalDepth: 0.6), .haze(opticalDepth: 0.9), .haze(opticalDepth: 0.7)])
            == .haze(opticalDepth: 0.9))
        #expect(reason([.jetStream(metersPerSecond: 40), .jetStream(metersPerSecond: 55)])
            == .jetStream(metersPerSecond: 55))
        #expect(reason([.gusts(metersPerSecond: 9), .gusts(metersPerSecond: 14), .gusts(metersPerSecond: 11)])
            == .gusts(metersPerSecond: 14))
        #expect(reason([.moon(illuminationPercent: 70), .moon(illuminationPercent: 72)])
            == .moon(illuminationPercent: 72))
        // Only hours in the best window count: the Bad hour at the end is outside it.
        let hours = [reasonHour(0, .cloud(percent: 30)), reasonHour(1, .cloud(percent: 55)),
                     reasonHour(2, .cloud(percent: 95), rating: .bad)]
        #expect(ForecastBuilder.nightScore(hours, \.deepSky).limitingFactor == .cloud(percent: 55))
    }

    /// Test: Night rating equals best window rating.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func nightRatingEqualsBestWindowRating() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        for night in nights {
            let planetary = BestWindow.find(night.hours.map { ($0.time, $0.planetary.rating) })
            let deep = BestWindow.find(night.hours.map { ($0.time, $0.deepSky.rating) })
            #expect(night.planetary.rating == planetary?.rating ?? .bad)
            #expect(night.planetary.window == planetary?.interval)
            #expect(night.deepSky.rating == deep?.rating ?? .bad)
        }
    }

    /// Test: Past hours are dropped.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func pastHoursAreDropped() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        for hour in nights.flatMap(\.hours) {
            #expect(hour.time >= now.addingTimeInterval(-3600))
        }
    }

    /// - Parameters:
    ///   - date: An instant.
    ///   - zone: A time zone.
    /// - Returns: Its local year, month and day.
    private func localDay(_ date: Date, _ zone: TimeZone) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.dateComponents([.year, .month, .day], from: date)
    }

    /// Between sunrise and noon, last night is over: the first night is this evening's.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func morningFirstNightIsThisEvening() throws {
        let (bundle, afternoon) = try londonBundle()
        let now = afternoon.addingTimeInterval(-6 * 3600)  // 09:00 local
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        #expect(nights.count == 7)
        #expect(nights.first?.window.eveningDate == localDay(now, bundle.weather.timeZone))
        #expect(nights.map(\.confidence) == [.normal, .normal, .normal, .low, .low, .low, .low])
    }

    /// Before dawn, the night in progress is still the first.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func beforeDawnFirstNightIsTheCurrentOne() throws {
        let (bundle, afternoon) = try londonBundle()
        let now = afternoon.addingTimeInterval(-13 * 3600)  // 02:00 local
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        #expect(nights.count == 7)
        let yesterday = localDay(now.addingTimeInterval(-86_400), bundle.weather.timeZone)
        #expect(nights.first?.window.eveningDate == yesterday)
        #expect(nights.first?.hours.isEmpty == false)
    }

    /// In the afternoon, the first night is tonight.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func afternoonFirstNightIsTonight() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        #expect(nights.first?.window.eveningDate == localDay(now, bundle.weather.timeZone))
    }

    /// Under the midnight sun no hour is dark, but in the afternoon the first night is still tonight.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func midnightSunAfternoonKeepsTonight() throws {
        let tromso = Coordinate(latitude: 69.65, longitude: 18.96)!
        let zone = TimeZone(identifier: "Europe/Oslo")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = calendar.date(from: DateComponents(year: 2026, month: 6, day: 20))!
        let bundle = ForecastBundle(weather: WeatherForecast(timeZone: zone, hours: []), aerosol: [:], fetchedAt: start)
        let now = start.addingTimeInterval(15 * 3600)
        let nights = ForecastBuilder.build(bundle, coordinate: tromso, now: now)
        #expect(nights.count == 7)
        #expect(nights.first?.window.eveningDate == localDay(now, zone))
    }

    /// Test: Midnight sun night is bad for deep sky.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func midnightSunNightIsBadForDeepSky() throws {
        let tromso = Coordinate(latitude: 69.65, longitude: 18.96)!
        let zone = TimeZone(identifier: "Europe/Oslo")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = calendar.date(from: DateComponents(year: 2026, month: 6, day: 20))!
        let hours = (0..<96).map { offset in
            WeatherHour(time: start.addingTimeInterval(Double(offset) * 3600), temperature: 12, dewPoint: 2,
                        relativeHumidity: 50, windSpeed10m: 2, windGusts10m: 3, visibility: 30000,
                        cloudCover: 0, cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0,
                        levels: [:])
        }
        let bundle = ForecastBundle(weather: WeatherForecast(timeZone: zone, hours: hours), aerosol: [:], fetchedAt: start)
        let nights = ForecastBuilder.build(bundle, coordinate: tromso, now: start.addingTimeInterval(13 * 3600))
        let night = try #require(nights.first)
        #expect(night.window.darkness == .none)
        #expect(night.deepSky.rating == .bad)
        #expect(night.deepSky.limitingFactor == .twilight)
    }

    /// Nights the weather models disagree on (a mean cloud spread of 40 points or more over the dark hours)
    /// are low confidence, for both scores; a close agreement leaves the confidence as it was.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func modelDisagreementLowersConfidence() throws {
        let (plain, now) = clearBundle()
        let first = try #require(ForecastBuilder.build(plain, coordinate: london, now: now).first)
        #expect(first.confidence == .normal && first.seeingConfidence == .normal && first.cloudSpread == nil)

        /// The clear bundle with the same model spread in every hour.
        /// - Parameter value: The spread, percentage points of cloud (0 to 100).
        /// - Returns: The bundle.
        func withSpread(_ value: Double) -> ForecastBundle {
            ForecastBundle(weather: plain.weather, aerosol: plain.aerosol, fetchedAt: plain.fetchedAt,
                           cloudSpread: Dictionary(uniqueKeysWithValues: plain.weather.hours.map { ($0.time, value) }))
        }
        let split = try #require(ForecastBuilder.build(withSpread(55), coordinate: london, now: now).first)
        #expect(split.confidence == .low && split.seeingConfidence == .low)
        #expect(split.cloudSpread == 55 && split.modelsDisagree)
        let close = try #require(ForecastBuilder.build(withSpread(15), coordinate: london, now: now).first)
        #expect(close.confidence == .normal && close.cloudSpread == 15 && !close.modelsDisagree)
    }
}

/// Ignoring the Moon for deep sky, around the full Moon of 24 December 2026 in London.
struct IgnoreMoonTests {
    /// London.
    private let london = Coordinate(latitude: 51.51, longitude: -0.13)!
    /// London's time zone.
    private let zone = TimeZone(identifier: "Europe/London")!

    /// Clear, dry, calm hours from noon on 23 December, with the afternoon as `now`.
    /// - Returns: The bundle and "now".
    private func moonlitBundle() -> (ForecastBundle, Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!
        let hours = (0..<48).map { offset in
            WeatherHour(time: start.addingTimeInterval(Double(offset) * 3600), temperature: 5, dewPoint: -5,
                        relativeHumidity: 50, windSpeed10m: 1, windGusts10m: 2, visibility: 30000,
                        cloudCover: 0, cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:])
        }
        let bundle = ForecastBundle(weather: WeatherForecast(timeZone: zone, hours: hours), aerosol: [:], fetchedAt: start)
        return (bundle, start.addingTimeInterval(3 * 3600))
    }

    /// Test: Moon limits deep sky unless ignored.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func moonLimitsDeepSkyUnlessIgnored() throws {
        let (bundle, now) = moonlitBundle()
        let withMoon = try #require(ForecastBuilder.build(bundle, coordinate: london, now: now).first)
        let ignoring = try #require(ForecastBuilder.build(
            bundle, coordinate: london, now: now, options: ScoringOptions(ignoreMoon: true)
        ).first)
        #expect(ignoring.hours.map(\.time) == withMoon.hours.map(\.time))

        // An hour with the Sun below −18° and a bright Moon up.
        let index = try #require(withMoon.hours.firstIndex { $0.sunAltitude < -18 && $0.moonAltitude > 20 })
        let moonlit = withMoon.hours[index], dark = ignoring.hours[index]
        guard case .moon = moonlit.deepSky.limitingFactor else {
            Issue.record("Expected the Moon to limit deep sky, got \(moonlit.deepSky)")
            return
        }
        #expect(dark.deepSky == Score(rating: .excellent, limitingFactor: .none))
        #expect(dark.deepSky.rating > moonlit.deepSky.rating)
        // The Moon itself is still reported.
        #expect(dark.moonAltitude == moonlit.moonAltitude)
        #expect(dark.moonIllumination == moonlit.moonIllumination)

        // Night scores: no hour and no night is limited by the Moon, and the night rates higher.
        guard case .moon = withMoon.deepSky.limitingFactor else {
            Issue.record("Expected the night limited by the Moon, got \(withMoon.deepSky)")
            return
        }
        for hour in ignoring.hours {
            if case .moon = hour.deepSky.limitingFactor { Issue.record("Moon factor at \(hour.time)") }
        }
        #expect(ignoring.deepSky.rating > withMoon.deepSky.rating)
        #expect(ignoring.deepSky.window == BestWindow.find(ignoring.hours.map { ($0.time, $0.deepSky.rating) })?.interval)
        #expect(ignoring.moonIlluminationAtMidnight == withMoon.moonIlluminationAtMidnight)

        // Planetary is unaffected.
        #expect(ignoring.hours.map(\.planetary) == withMoon.hours.map(\.planetary))
        #expect(ignoring.planetary == withMoon.planetary)
    }

    /// Test: Default options keep the moon.
    @Test func defaultOptionsKeepTheMoon() {
        #expect(ScoringOptions().ignoreMoon == false)
    }
}
