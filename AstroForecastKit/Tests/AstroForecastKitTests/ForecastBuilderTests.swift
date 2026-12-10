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

    @Test func confidenceBands() throws {
        let (bundle, now) = try londonBundle()
        let nights = ForecastBuilder.build(bundle, coordinate: london, now: now)
        for (index, night) in nights.enumerated() {
            #expect(night.confidence == (index < 3 ? .normal : .low))
            #expect(night.seeingConfidence == (index < 2 ? .normal : .low))
        }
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
