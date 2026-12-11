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

    // MARK: Best night this week

    /// Nights on consecutive evenings from 9 December, each with the given deep-sky rating (planetary Bad).
    private func week(_ ratings: [Rating], confidence: Confidence = .normal) -> [NightForecast] {
        ratings.enumerated().map { index, rating in
            var n = night(planetary: score(.bad), deepSky: NightScore(
                rating: rating, window: interval(hours: 3, startOffset: Double(index) * 24), limitingFactor: .none))
            n.window.eveningDate = DateComponents(year: 2026, month: 12, day: 9 + index)
            n.window.start = evening.addingTimeInterval(Double(index) * 86_400)
            n.confidence = index >= 3 ? confidence : .normal
            return n
        }
    }

    private func bestRule(threshold: Rating = .good) -> NotificationRule {
        var rule = enabled(.deepSky, threshold: threshold)
        rule.bestNightOfWeek = true
        return rule
    }

    @Test func bestNightIsTheHighestLaterNight() throws {
        let best = try #require(NotificationDecider.bestNight(
            nights: week([.fair, .good, .excellent, .good]), placeID: placeID, rule: bestRule(), alreadySent: []))
        #expect(best.rating == .excellent)
        #expect(best.kind == .deepSky)
        #expect(best.eveningDate == DateComponents(year: 2026, month: 12, day: 11))
        #expect(best.nightKey == "best-\(placeID.uuidString)-2026-12-11")
    }

    @Test func bestNightNeedsTheOptionAndTheRule() {
        var rule = bestRule()
        rule.bestNightOfWeek = false
        #expect(NotificationDecider.bestNight(nights: week([.fair, .excellent]), placeID: placeID, rule: rule, alreadySent: []) == nil)
        rule = bestRule()
        rule.enabled = false
        #expect(NotificationDecider.bestNight(nights: week([.fair, .excellent]), placeID: placeID, rule: rule, alreadySent: []) == nil)
    }

    /// Tonight's own alert covers a best night that is tonight, including a tie with a later night.
    @Test func noBestNightAlertWhenTonightIsAsGood() {
        #expect(NotificationDecider.bestNight(
            nights: week([.excellent, .good, .excellent]), placeID: placeID, rule: bestRule(), alreadySent: []) == nil)
    }

    @Test func bestNightMustMeetTheThreshold() {
        #expect(NotificationDecider.bestNight(
            nights: week([.bad, .fair, .fair]), placeID: placeID, rule: bestRule(threshold: .good), alreadySent: []) == nil)
    }

    /// Ties go to the earliest night; a low-confidence night (far ahead) is not announced.
    @Test func bestNightPrefersTheEarliestConfidentNight() throws {
        let best = try #require(NotificationDecider.bestNight(
            nights: week([.fair, .good, .good, .excellent], confidence: .low), placeID: placeID, rule: bestRule(),
            alreadySent: []))
        #expect(best.eveningDate == DateComponents(year: 2026, month: 12, day: 10))
    }

    @Test func bestNightIsAnnouncedOnce() {
        let key = "best-\(placeID.uuidString)-2026-12-11"
        #expect(NotificationDecider.bestNight(
            nights: week([.fair, .good, .excellent]), placeID: placeID, rule: bestRule(), alreadySent: [key]) == nil)
    }

    /// A rule saved before the option existed still decodes, with the option off.
    @Test func oldRuleDecodesWithBestNightOff() throws {
        let json = #"{"enabled":true,"scoreKind":"either","threshold":4,"hour":16,"minute":0}"#
        let rule = try JSONDecoder().decode(NotificationRule.self, from: Data(json.utf8))
        #expect(rule.enabled && !rule.bestNightOfWeek)
    }
}
