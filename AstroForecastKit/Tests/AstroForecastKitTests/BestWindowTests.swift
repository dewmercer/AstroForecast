import Foundation
import Testing
@testable import AstroForecastKit

struct BestWindowTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func hours(_ values: [Int]) -> [(time: Date, rating: Rating)] {
        values.enumerated().map { (t0.addingTimeInterval(Double($0.offset) * 3600), Rating(rawValue: $0.element)!) }
    }

    private func hourSpan(_ interval: DateInterval) -> [Int] {
        [Int(interval.start.timeIntervalSince(t0) / 3600), Int(interval.end.timeIntervalSince(t0) / 3600)]
    }

    @Test func prefersTwoHourRunOverSinglePeak() throws {
        let result = try #require(BestWindow.find(hours([3, 5, 3, 4, 4, 4, 2])))
        #expect(result.rating == .good)
        #expect(hourSpan(result.interval) == [3, 6])
    }

    @Test func longestRunWins() throws {
        let result = try #require(BestWindow.find(hours([4, 4, 2, 4, 4, 4])))
        #expect(result.rating == .good)
        #expect(hourSpan(result.interval) == [3, 6])
    }

    @Test func earliestOnTie() throws {
        let result = try #require(BestWindow.find(hours([4, 4, 2, 4, 4])))
        #expect(hourSpan(result.interval) == [0, 2])
    }

    @Test func singleHourFallback() throws {
        let result = try #require(BestWindow.find(hours([2, 4, 2])))
        #expect(result.rating == .good)
        #expect(hourSpan(result.interval) == [1, 2])
    }

    @Test func gapsBreakRuns() throws {
        let input: [(time: Date, rating: Rating)] = [
            (t0, .good), (t0.addingTimeInterval(7200), .good),
        ]
        let result = try #require(BestWindow.find(input))
        #expect(hourSpan(result.interval) == [0, 1])
    }

    @Test func emptyIsNil() {
        #expect(BestWindow.find([]) == nil)
    }
}
