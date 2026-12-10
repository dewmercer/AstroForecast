import Foundation
import Testing
@testable import AstroForecastKit

struct NotificationDeciderTests {
    private let placeID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    private let evening = Date(timeIntervalSince1970: 1_800_000_000)

    private func interval(hours: Double, startOffset: Double = 0) -> DateInterval {
        DateInterval(start: evening.addingTimeInterval(startOffset * 3600), duration: hours * 3600)
    }

    private func night(planetary: NightScore, deepSky: NightScore) -> NightForecast {
        let window = NightWindow(
            eveningDate: DateComponents(year: 2026, month: 12, day: 9),
            start: evening, end: evening.addingTimeInterval(86_400), timeZone: TimeZone(identifier: "UTC")!,
            darkness: .astronomical, darkInterval: nil, darkHours: [])
        return NightForecast(window: window, hours: [], planetary: planetary, deepSky: deepSky,
                             confidence: .normal, seeingConfidence: .normal, moonIlluminationAtMidnight: 0,
                             moon: MoonNight(isUpAtStart: false, events: [], illumination: nil))
    }

    private func score(_ rating: Rating, hours: Double? = 3, startOffset: Double = 0) -> NightScore {
        NightScore(rating: rating, window: hours.map { interval(hours: $0, startOffset: startOffset) },
                   limitingFactor: .none)
    }

    private func enabled(_ kind: ScoreKind = .either, threshold: Rating = .good) -> NotificationRule {
        NotificationRule(enabled: true, scoreKind: kind, threshold: threshold)
    }

    @Test func defaultRuleIsDisabled() {
        let rule = NotificationRule()
        #expect(!rule.enabled && rule.placeID == nil && rule.scoreKind == .either
                && rule.threshold == .good && rule.hour == 16 && rule.minute == 0)
    }

    @Test func disabledReturnsNil() {
        let n = night(planetary: score(.excellent), deepSky: score(.excellent))
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: NotificationRule(), alreadySent: []) == nil)
    }

    @Test func belowThresholdNil() {
        let n = night(planetary: score(.fair), deepSky: score(.fair))
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []) == nil)
    }

    @Test func oneHourWindowNil() {
        let n = night(planetary: score(.excellent, hours: 1), deepSky: score(.excellent, hours: 1))
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []) == nil)
    }

    @Test func nilWindowNil() {
        let n = night(planetary: score(.excellent, hours: nil), deepSky: score(.excellent, hours: nil))
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []) == nil)
    }

    @Test func twoHourGoodWindowFires() throws {
        let n = night(planetary: score(.good, hours: 2), deepSky: score(.poor))
        let d = try #require(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []))
        #expect(d.kind == .planetary)
        #expect(d.rating == .good)
        #expect(d.window == interval(hours: 2))
        #expect(d.nightKey == "11111111-2222-3333-4444-555555555555-2026-12-09")
    }

    @Test func eitherPicksHigher() throws {
        let n = night(planetary: score(.good), deepSky: score(.excellent))
        let d = try #require(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []))
        #expect(d.kind == .deepSky)
        #expect(d.rating == .excellent)
    }

    @Test func eitherTiePrefersPlanetary() throws {
        let n = night(planetary: score(.good), deepSky: score(.good))
        let d = try #require(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []))
        #expect(d.kind == .planetary)
    }

    @Test func eitherIgnoresShortHigherCandidate() throws {
        let n = night(planetary: score(.good), deepSky: score(.excellent, hours: 1))
        let d = try #require(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []))
        #expect(d.kind == .planetary)
    }

    @Test func specificKindIgnoresOther() {
        let n = night(planetary: score(.excellent), deepSky: score(.poor))
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(.deepSky), alreadySent: []) == nil)
    }

    @Test func alreadySentSuppresses() {
        let n = night(planetary: score(.excellent), deepSky: score(.excellent))
        let key = "\(placeID.uuidString)-2026-12-09"
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: [key]) == nil)
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: ["other"]) != nil)
    }

    @Test func preDawnWindowStillFires() throws {
        let n = night(planetary: score(.poor), deepSky: score(.good, hours: 3, startOffset: 7))
        let d = try #require(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []))
        #expect(d.window == interval(hours: 3, startOffset: 7))
    }
}
