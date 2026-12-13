import Foundation
import Testing
@testable import AstroForecastKit

struct ObservationWindowTests {
    @Test func coversHoursFromStartToBeforeEnd() {
        let evening = ObservationWindow(startHour: 19, endHour: 24)
        #expect(evening.length == 5)
        #expect((0..<24).filter(evening.contains(hour:)) == [19, 20, 21, 22, 23])
    }

    @Test func wrapsPastMidnight() {
        let late = ObservationWindow(startHour: 22, endHour: 2)
        #expect(late.length == 4)
        #expect((0..<24).filter(late.contains(hour:)) == [0, 1, 22, 23])
    }

    @Test func equalEndsCoverTheWholeDay() {
        #expect(ObservationWindow(startHour: 0, endHour: 24).length == 24)
        #expect(ObservationWindow(startHour: 18, endHour: 18).length == 24)
    }

    @Test func clampsHours() {
        #expect(ObservationWindow(startHour: -3, endHour: 30) == ObservationWindow(startHour: 0, endHour: 24))
    }
}

struct NightRatingOptionsTests {
    @Test func defaults() {
        let options = NightRatingOptions()
        #expect(options.windows.isEmpty)
        #expect(options.ignoreTwilight == false)
        #expect(options.consecutiveHours == 1)
        #expect(ScoringOptions().night == options)
    }

    @Test func keepsAtMostTwoWindowsAndClampsHours() {
        let window = ObservationWindow(startHour: 19, endHour: 24)
        let options = NightRatingOptions(windows: [window, window, window], consecutiveHours: 40)
        #expect(options.windows.count == 2)
        #expect(options.consecutiveHours == NightRatingOptions.consecutiveHoursRange.upperBound)
        #expect(NightRatingOptions(consecutiveHours: 0).consecutiveHours == 1)
    }

    @Test func roundTripsAndReadsMissingKeys() throws {
        let options = NightRatingOptions(
            windows: [ObservationWindow(startHour: 19, endHour: 24), ObservationWindow(startHour: 4, endHour: 6)],
            ignoreTwilight: true, consecutiveHours: 3
        )
        let data = try JSONEncoder().encode(options)
        #expect(try JSONDecoder().decode(NightRatingOptions.self, from: data) == options)
        #expect(try JSONDecoder().decode(NightRatingOptions.self, from: Data("{}".utf8)) == NightRatingOptions())
    }

    @Test func windowsUseThePlacesZone() {
        // 1_800_000_000 is 08:00 UTC, 03:00 in New York.
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        let options = NightRatingOptions(windows: [ObservationWindow(startHour: 2, endHour: 4)])
        #expect(options.isInWindows(time, timeZone: TimeZone(identifier: "America/New_York")!))
        #expect(!options.isInWindows(time, timeZone: TimeZone(identifier: "UTC")!))
        #expect(NightRatingOptions().isInWindows(time, timeZone: TimeZone(identifier: "UTC")!))
    }

    @Test func splitsHoursByWindow() {
        let utc = TimeZone(identifier: "UTC")!
        // Hours from 18:00 UTC to 05:00.
        let times = (0..<12).map { Date(timeIntervalSince1970: 1_800_000_000 + Double(10 + $0) * 3600) }
        let options = NightRatingOptions(windows: [ObservationWindow(startHour: 4, endHour: 6), ObservationWindow(startHour: 22, endHour: 1)])
        let hours = options.hoursByWindow(times, time: { $0 }, timeZone: utc).map { $0.map { Int($0.timeIntervalSince1970 / 3600) % 24 } }
        #expect(hours == [[4, 5], [22, 23, 0]])
        #expect(NightRatingOptions().hoursByWindow(times, time: { $0 }, timeZone: utc) == [times])
    }
}

struct BestAverageTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func hours(_ values: [Int], skipping gap: Int? = nil) -> [(time: Date, rating: Rating)] {
        values.enumerated().map { offset, value in
            let hour = gap.map { offset >= $0 ? offset + 1 : offset } ?? offset
            return (t0.addingTimeInterval(Double(hour) * 3600), Rating(rawValue: value)!)
        }
    }

    private func span(_ interval: DateInterval) -> [Int] {
        [Int(interval.start.timeIntervalSince(t0) / 3600), Int(interval.end.timeIntervalSince(t0) / 3600)]
    }

    @Test func picksTheBestAverageRun() throws {
        // Runs of 3: 3.0, 3.67, 4.33, 3.67 -> hours 2-5, rated 4.
        let result = try #require(BestWindow.bestAverage(hours([2, 4, 3, 4, 5, 2]), length: 3))
        #expect(result.rating == .good)
        #expect(span(result.interval) == [2, 5])
    }

    @Test func averageRoundsHalfUp() throws {
        let result = try #require(BestWindow.bestAverage(hours([3, 4]), length: 2))
        #expect(result.rating == .good)
    }

    @Test func earliestRunWinsATie() throws {
        let result = try #require(BestWindow.bestAverage(hours([4, 4, 1, 4, 4]), length: 2))
        #expect(span(result.interval) == [0, 2])
    }

    @Test func runsDoNotCrossAGap() throws {
        // Hours 0, 1 then 3, 4: no run of three.
        #expect(BestWindow.bestAverage(hours([5, 5, 5, 5], skipping: 2), length: 3) == nil)
        let result = try #require(BestWindow.bestAverage(hours([2, 2, 5, 5], skipping: 2), length: 2))
        #expect(span(result.interval) == [3, 5])
    }

    @Test func tooFewHoursIsNil() {
        #expect(BestWindow.bestAverage(hours([5, 5]), length: 3) == nil)
        #expect(BestWindow.bestAverage([], length: 1) == nil)
    }
}

struct NightScoreOptionsTests {
    private let utc = TimeZone(identifier: "UTC")!
    /// 18:00 UTC.
    private let evening = Date(timeIntervalSince1970: 1_800_000_000 + 10 * 3600)
    private let weather = WeatherHour(
        time: Date(timeIntervalSince1970: 0), temperature: 5, dewPoint: 0, relativeHumidity: 50,
        windSpeed10m: 1, windGusts10m: 2, visibility: nil, cloudCover: 0,
        cloudCoverLow: 0, cloudCoverMid: 0, cloudCoverHigh: 0, levels: [:]
    )

    /// Hours from 18:00 UTC with these deep-sky ratings; `sun` gives each hour's Sun altitude (default −30°).
    private func night(_ ratings: [Int], sun: (Int) -> Double = { _ in -30 }) -> [HourForecast] {
        let seeing = SeeingEstimate(rating: .good, arcseconds: 1...2, jetStreamSpeed: nil, maxShear: nil)
        return ratings.enumerated().map { offset, value in
            let rating = Rating(rawValue: value)!
            let score = Score(rating: rating, limitingFactor: rating == .excellent ? .none : .cloud(percent: 60))
            return HourForecast(time: evening.addingTimeInterval(Double(offset) * 3600), weather: weather,
                                seeing: seeing, transparency: .good, dewRisk: false, sunAltitude: sun(offset),
                                moonAltitude: -10, moonIllumination: 0, planetary: score, deepSky: score)
        }
    }

    private func score(_ hours: [HourForecast], _ options: NightRatingOptions) -> NightScore {
        ForecastBuilder.nightScore(hours, \.deepSky, options: options, twilightAltitude: -18, timeZone: utc)
    }

    private func hourOf(_ date: Date?) -> Int? {
        date.map { Int($0.timeIntervalSince1970 / 3600) % 24 }
    }

    @Test func defaultsMatchTheBestWindow() {
        let hours = night([2, 5, 2, 4, 4, 1])
        let best = BestWindow.find(hours.map { ($0.time, $0.deepSky.rating) })
        let result = score(hours, NightRatingOptions())
        #expect(result.rating == best?.rating)
        #expect(result.window == best?.interval)
    }

    @Test func hoursOutsideTheWindowsAreIgnored() {
        // 18:00 to 02:00: Excellent at 18-19 is outside both windows, 20-22 and 01-03.
        let hours = night([5, 5, 1, 1, 1, 1, 1, 4, 4])
        let windows = [ObservationWindow(startHour: 20, endHour: 22), ObservationWindow(startHour: 1, endHour: 3)]
        let result = score(hours, NightRatingOptions(windows: windows))
        #expect(result.rating == .good)
        #expect(hourOf(result.window?.start) == 1)
        #expect(hourOf(result.window?.end) == 3)
    }

    @Test func consecutiveHoursScoreByTheBestAverage() {
        // One clear hour is Excellent; the best three in a row (Good, Fair, Fair) average Fair.
        let hours = night([5, 1, 2, 4, 3, 3])
        #expect(score(hours, NightRatingOptions()).rating == .excellent)
        let three = score(hours, NightRatingOptions(consecutiveHours: 3))
        #expect(three.rating == .fair)
        #expect(hourOf(three.window?.start) == 21)
        #expect(three.window?.duration == TimeInterval(3 * 3600))
    }

    @Test func aWindowShorterThanTheRunIsIgnored() {
        // Window 18-20 is Excellent but two hours long; 22-02 is Fair.
        let hours = night([5, 5, 1, 1, 3, 3, 3, 3])
        let windows = [ObservationWindow(startHour: 18, endHour: 20), ObservationWindow(startHour: 22, endHour: 2)]
        let result = score(hours, NightRatingOptions(windows: windows, consecutiveHours: 3))
        #expect(result.rating == .fair)
        #expect(hourOf(result.window?.start) == 22)
    }

    @Test func noRunLongEnoughHasNoScore() {
        let hours = night([5, 5, 5, 5])
        let windows = [ObservationWindow(startHour: 18, endHour: 20)]
        let result = score(hours, NightRatingOptions(windows: windows, consecutiveHours: 3))
        #expect(result == NightScore(rating: .bad, window: nil, limitingFactor: .noObservingWindow))
    }

    @Test func theBetterWindowRatesTheNight() {
        // Window 1 (18-20) Fair, window 2 (00-02) Good.
        let hours = night([3, 3, 1, 1, 1, 1, 4, 4])
        let windows = [ObservationWindow(startHour: 18, endHour: 20), ObservationWindow(startHour: 0, endHour: 2)]
        let result = score(hours, NightRatingOptions(windows: windows))
        #expect(result.rating == .good)
        #expect(hourOf(result.window?.start) == 0)
        #expect(hourOf(result.window?.end) == 2)
    }

    @Test func adjoiningWindowsAreRatedApart() {
        // 18-20 and 20-22 touch, but neither alone holds three hours.
        let hours = night([5, 5, 5, 5])
        let windows = [ObservationWindow(startHour: 18, endHour: 20), ObservationWindow(startHour: 20, endHour: 22)]
        #expect(score(hours, NightRatingOptions(windows: windows, consecutiveHours: 3)).limitingFactor == .noObservingWindow)
        // With one hour, a tie goes to the earlier window, not a run across both.
        let one = score(hours, NightRatingOptions(windows: windows))
        #expect(one.rating == .excellent)
        #expect(hourOf(one.window?.start) == 18)
        #expect(one.window?.duration == TimeInterval(2 * 3600))
    }

    @Test func aTieGoesToTheLongerWindow() {
        let hours = night([4, 4, 1, 4, 4, 4])
        let windows = [ObservationWindow(startHour: 18, endHour: 20), ObservationWindow(startHour: 21, endHour: 24)]
        let result = score(hours, NightRatingOptions(windows: windows))
        #expect(hourOf(result.window?.start) == 21)
        #expect(result.window?.duration == TimeInterval(3 * 3600))
    }

    @Test func ignoringTwilightLeavesTwilightHoursOut() {
        // Fair twilight hours 18:00-19:00, then dark hours rated Poor, Fair, Fair: every 3-hour run totals 8.
        let hours = night([3, 3, 2, 3, 3]) { $0 < 2 ? -14 : -30 }
        let counted = score(hours, NightRatingOptions(consecutiveHours: 3))
        let ignored = score(hours, NightRatingOptions(ignoreTwilight: true, consecutiveHours: 3))
        #expect(hourOf(counted.window?.start) == 18)
        #expect(ignored.rating == .fair)
        #expect(hourOf(ignored.window?.start) == 20)
    }

    @Test func aNightOfTwilightOnlyIsLimitedByTwilight() {
        let hours = night([3, 3, 3]) { _ in -14 }
        let result = score(hours, NightRatingOptions(ignoreTwilight: true))
        #expect(result == NightScore(rating: .bad, window: nil, limitingFactor: .twilight))
    }

    @Test func planetsUseCivilTwilight() {
        // Nautical twilight hours count for planets even when twilight is ignored.
        let hours = night([4, 4, 4]) { _ in -10 }
        let result = ForecastBuilder.nightScore(
            hours, \.planetary, options: NightRatingOptions(ignoreTwilight: true),
            twilightAltitude: NightRatingOptions.planetaryTwilightAltitude, timeZone: utc
        )
        #expect(result.rating == .good)
    }
}
