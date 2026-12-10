import Foundation
import Testing
@testable import AstroForecastKit

struct ForecastBuilderTests {
    private let london = Coordinate(latitude: 51.51, longitude: -0.13)!

    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    private func londonBundle() throws -> (ForecastBundle, Date) {
        let weather = try OpenMeteoDecoder.forecast(from: fixture("forecast-london"))
        let aerosol = try AirQualityDecoder.aerosolOpticalDepth(from: fixture("air-quality-london"))
        let first = weather.hours[0].time
        return (ForecastBundle(weather: weather, aerosol: aerosol, fetchedAt: first), first.addingTimeInterval(15 * 3600))
    }

    @Test func buildsSevenNights() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        #expect(nights.count == 7)
        #expect(nights.contains { !$0.hours.isEmpty })
    }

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

    @Test func eachNightHasItsMoonRiseAndSet() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        for night in nights {
            let interval = DateInterval(start: night.window.start, end: night.window.end)
            #expect(night.moon == Lunar.riseAndSet(in: interval, coordinate: london))
        }
        #expect(nights.contains { !$0.moon.events.isEmpty })
    }

    @Test func confidenceBands() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        #expect(nights.map(\.confidence) == [.normal, .normal, .normal, .low, .low, .low, .low])
        #expect(nights.map(\.seeingConfidence) == [.normal, .normal, .low, .low, .low, .low, .low])
    }

    @Test func limitingFactorIgnoresHourAtWindowEnd() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let weather = WeatherHour(time: t0, temperature: 5, dewPoint: 0, relativeHumidity: 50,
                                  windSpeed10m: 1, windGusts10m: 2, visibility: nil, cloudCover: 0,
                                  cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:])
        let seeing = SeeingEstimate(rating: .good, arcseconds: 1...2, jetStreamSpeed: nil, maxShear: nil)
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

    /// A smoky night: the hour's AOD is kept for the grid, and the night names smoke even though
    /// each hour's AOD differs a little.
    @Test func smokeLimitsTheNight() throws {
        let (bundle, now) = try londonBundle()
        var aerosol: [Date: Double] = [:]
        for time in bundle.weather.hours.map(\.time) {
            aerosol[time] = 1.5 + Double(Int(time.timeIntervalSince1970 / 3600) % 3) / 10
        }
        let smoky = ForecastBundle(weather: bundle.weather, aerosol: aerosol, fetchedAt: bundle.fetchedAt)
        for options in [ScoringOptions(), ScoringOptions(ignoreMoon: true)] {
            let nights = ForecastBuilder.build(smoky, coordinate: london, now: now, options: options)
            let night = try #require(nights.first { night in night.hours.contains { $0.weather.cloudCover < 80 } })
            for hour in night.hours {
                #expect(hour.aerosolOpticalDepth == smoky.aerosol[hour.time])
                #expect(hour.deepSky.rating == .bad)
            }
            #expect(night.hours.contains { hour in
                if case .haze = hour.deepSky.limitingFactor { true } else { false }
            })
            let clearHours = night.hours.filter { $0.weather.cloudCover < 80 && $0.sunAltitude < -6 }
            if clearHours.count > night.hours.count / 2 {
                guard case .haze = night.deepSky.limitingFactor else {
                    Issue.record("Expected smoke to limit the night, got \(night.deepSky)")
                    return
                }
            }
        }
    }

    /// Hour-to-hour differences in a factor's value don't split its count.
    @Test func nightReasonCountsAFactorAcrossValues() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let weather = WeatherHour(time: t0, temperature: 5, dewPoint: 0, relativeHumidity: 50,
                                  windSpeed10m: 1, windGusts10m: 2, visibility: nil, cloudCover: 0,
                                  cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:])
        let seeing = SeeingEstimate(rating: .good, arcseconds: 1...2, jetStreamSpeed: nil, maxShear: nil)
        func hour(_ offset: Double, _ factor: LimitingFactor) -> HourForecast {
            let score = Score(rating: .poor, limitingFactor: factor)
            return HourForecast(time: t0.addingTimeInterval(offset * 3600), weather: weather, seeing: seeing,
                                transparency: .good, dewRisk: false, sunAltitude: -30, moonAltitude: -10,
                                moonIllumination: 0, planetary: score, deepSky: score)
        }
        let hours = [hour(0, .moon(illuminationPercent: 50)), hour(1, .haze(opticalDepth: 0.6)),
                     hour(2, .haze(opticalDepth: 0.7)), hour(3, .moon(illuminationPercent: 50)),
                     hour(4, .haze(opticalDepth: 0.8))]
        #expect(ForecastBuilder.nightScore(hours, \.deepSky).limitingFactor == .haze(opticalDepth: 0.6))
    }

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

    @Test func pastHoursAreDropped() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        for hour in nights.flatMap(\.hours) {
            #expect(hour.time >= now.addingTimeInterval(-3600))
        }
    }

    private func localDay(_ date: Date, _ zone: TimeZone) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.dateComponents([.year, .month, .day], from: date)
    }

    /// Between sunrise and noon, last night is over: the first night is this evening's.
    @Test func morningFirstNightIsThisEvening() throws {
        let (bundle, afternoon) = try londonBundle()
        let now = afternoon.addingTimeInterval(-6 * 3600)  // 09:00 local
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        #expect(nights.count == 7)
        #expect(nights.first?.window.eveningDate == localDay(now, bundle.weather.timeZone))
        #expect(nights.map(\.confidence) == [.normal, .normal, .normal, .low, .low, .low, .low])
    }

    /// Before dawn, the night in progress is still the first.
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
    @Test func afternoonFirstNightIsTonight() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        #expect(nights.first?.window.eveningDate == localDay(now, bundle.weather.timeZone))
    }

    /// Under the midnight sun no hour is dark, but in the afternoon the first night is still tonight.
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
}

/// Ignoring the Moon for deep sky, around the full Moon of 24 December 2026 in London.
struct IgnoreMoonTests {
    private let london = Coordinate(latitude: 51.51, longitude: -0.13)!
    private let zone = TimeZone(identifier: "Europe/London")!

    /// Clear, dry, calm hours from noon on 23 December, with the afternoon as `now`.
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

    @Test func defaultOptionsKeepTheMoon() {
        #expect(ScoringOptions().ignoreMoon == false)
    }
}
