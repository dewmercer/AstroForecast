// AstroForecastKit/Tests/AstroForecastKitTests/NotificationDeciderTests.swift
//
// Purpose:
//   Tests for the evening alert decision and the week's best-night alert.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for Notification Decider.
struct NotificationDeciderTests {
    /// A fixed place id, so night keys are predictable.
    private let placeID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    /// The evening the test nights start on.
    private let evening = Date(timeIntervalSince1970: 1_800_000_000)

    /// - Parameters:
    ///   - hours: The window's length.
    ///   - startOffset: Hours after `evening` it starts; 0 by default.
    /// - Returns: The window.
    private func interval(hours: Double, startOffset: Double = 0) -> DateInterval {
        DateInterval(start: evening.addingTimeInterval(startOffset * 3600), duration: hours * 3600)
    }

    /// A night with these scores and normal confidence.
    /// - Parameters:
    ///   - planetary: The planetary score.
    ///   - deepSky: The deep-sky score.
    /// - Returns: The night.
    private func night(planetary: NightScore, deepSky: NightScore) -> NightForecast {
        let window = NightWindow(
            eveningDate: DateComponents(year: 2026, month: 12, day: 9),
            start: evening, end: evening.addingTimeInterval(86_400), timeZone: TimeZone(identifier: "UTC")!,
            darkness: .astronomical, darkInterval: nil, darkHours: [])
        return NightForecast(window: window, hours: [], planetary: planetary, deepSky: deepSky,
                             confidence: .normal, seeingConfidence: .normal, moonIlluminationAtMidnight: 0,
                             moon: MoonNight(isUpAtStart: false, events: [], illumination: nil))
    }

    /// A night score with a window of `hours` (none when nil).
    /// - Parameters:
    ///   - rating: The rating.
    ///   - hours: The window's length; 3 by default.
    ///   - startOffset: Hours after `evening` the window starts.
    /// - Returns: The score.
    private func score(_ rating: Rating, hours: Double? = 3, startOffset: Double = 0) -> NightScore {
        NightScore(rating: rating, window: hours.map { interval(hours: $0, startOffset: startOffset) },
                   limitingFactor: .none)
    }

    /// An enabled rule.
    /// - Parameters:
    ///   - kind: The score kind; either by default.
    ///   - threshold: The threshold; Good by default.
    /// - Returns: The rule.
    private func enabled(_ kind: ScoreKind = .either, threshold: Rating = .good) -> NotificationRule {
        NotificationRule(enabled: true, scoreKind: kind, threshold: threshold)
    }

    /// Test: Default rule is disabled.
    @Test func defaultRuleIsDisabled() {
        let rule = NotificationRule()
        #expect(!rule.enabled && rule.placeID == nil && rule.scoreKind == .either
                && rule.threshold == .good && rule.hour == 16 && rule.minute == 0)
    }

    /// Test: Disabled returns nil.
    @Test func disabledReturnsNil() {
        let n = night(planetary: score(.excellent), deepSky: score(.excellent))
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: NotificationRule(), alreadySent: []) == nil)
    }

    /// Test: Below threshold nil.
    @Test func belowThresholdNil() {
        let n = night(planetary: score(.fair), deepSky: score(.fair))
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []) == nil)
    }

    /// Test: One hour window nil.
    @Test func oneHourWindowNil() {
        let n = night(planetary: score(.excellent, hours: 1), deepSky: score(.excellent, hours: 1))
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []) == nil)
    }

    /// Test: Nil window nil.
    @Test func nilWindowNil() {
        let n = night(planetary: score(.excellent, hours: nil), deepSky: score(.excellent, hours: nil))
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []) == nil)
    }

    /// Test: Two hour good window fires.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func twoHourGoodWindowFires() throws {
        let n = night(planetary: score(.good, hours: 2), deepSky: score(.poor))
        let d = try #require(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []))
        #expect(d.kind == .planetary)
        #expect(d.rating == .good)
        #expect(d.window == interval(hours: 2))
        #expect(d.nightKey == "11111111-2222-3333-4444-555555555555-2026-12-09")
    }

    /// Test: Either picks higher.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func eitherPicksHigher() throws {
        let n = night(planetary: score(.good), deepSky: score(.excellent))
        let d = try #require(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []))
        #expect(d.kind == .deepSky)
        #expect(d.rating == .excellent)
    }

    /// Test: Either tie prefers planetary.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func eitherTiePrefersPlanetary() throws {
        let n = night(planetary: score(.good), deepSky: score(.good))
        let d = try #require(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []))
        #expect(d.kind == .planetary)
    }

    /// Test: Either ignores short higher candidate.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func eitherIgnoresShortHigherCandidate() throws {
        let n = night(planetary: score(.good), deepSky: score(.excellent, hours: 1))
        let d = try #require(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []))
        #expect(d.kind == .planetary)
    }

    /// Test: Specific kind ignores other.
    @Test func specificKindIgnoresOther() {
        let n = night(planetary: score(.excellent), deepSky: score(.poor))
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(.deepSky), alreadySent: []) == nil)
    }

    /// Test: Already sent suppresses.
    @Test func alreadySentSuppresses() {
        let n = night(planetary: score(.excellent), deepSky: score(.excellent))
        let key = "\(placeID.uuidString)-2026-12-09"
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: [key]) == nil)
        #expect(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: ["other"]) != nil)
    }

    /// Test: Pre dawn window still fires.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func preDawnWindowStillFires() throws {
        let n = night(planetary: score(.poor), deepSky: score(.good, hours: 3, startOffset: 7))
        let d = try #require(NotificationDecider.decide(tonight: n, placeID: placeID, rule: enabled(), alreadySent: []))
        #expect(d.window == interval(hours: 3, startOffset: 7))
    }

    // MARK: Best night this week

    /// Nights on consecutive evenings from 9 December, each with the given deep-sky rating (planetary Bad).
    /// - Parameters:
    ///   - ratings: Each night's deep-sky rating.
    ///   - confidence: Each night's confidence; normal by default.
    /// - Returns: The nights.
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

    /// An enabled rule that also announces the week's best night.
    /// - Parameter threshold: The threshold; Good by default.
    /// - Returns: The rule.
    private func bestRule(threshold: Rating = .good) -> NotificationRule {
        var rule = enabled(.deepSky, threshold: threshold)
        rule.bestNightOfWeek = true
        return rule
    }

    /// Test: Best night is the highest later night.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func bestNightIsTheHighestLaterNight() throws {
        let best = try #require(NotificationDecider.bestNight(
            nights: week([.fair, .good, .excellent, .good]), placeID: placeID, rule: bestRule(), alreadySent: []))
        #expect(best.rating == .excellent)
        #expect(best.kind == .deepSky)
        #expect(best.eveningDate == DateComponents(year: 2026, month: 12, day: 11))
        #expect(best.nightKey == "best-\(placeID.uuidString)-2026-12-11")
    }

    /// Test: Best night needs the option and the rule.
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

    /// Test: Best night must meet the threshold.
    @Test func bestNightMustMeetTheThreshold() {
        #expect(NotificationDecider.bestNight(
            nights: week([.bad, .fair, .fair]), placeID: placeID, rule: bestRule(threshold: .good), alreadySent: []) == nil)
    }

    /// Ties go to the earliest night; a low-confidence night (far ahead) is not announced.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func bestNightPrefersTheEarliestConfidentNight() throws {
        let best = try #require(NotificationDecider.bestNight(
            nights: week([.fair, .good, .good, .excellent], confidence: .low), placeID: placeID, rule: bestRule(),
            alreadySent: []))
        #expect(best.eveningDate == DateComponents(year: 2026, month: 12, day: 10))
    }

    /// Test: Best night is announced once.
    @Test func bestNightIsAnnouncedOnce() {
        let key = "best-\(placeID.uuidString)-2026-12-11"
        #expect(NotificationDecider.bestNight(
            nights: week([.fair, .good, .excellent]), placeID: placeID, rule: bestRule(), alreadySent: [key]) == nil)
    }

    /// A rule saved before the option existed still decodes, with the option off.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func oldRuleDecodesWithBestNightOff() throws {
        let json = #"{"enabled":true,"scoreKind":"either","threshold":4,"hour":16,"minute":0}"#
        let rule = try JSONDecoder().decode(NotificationRule.self, from: Data(json.utf8))
        #expect(rule.enabled && !rule.bestNightOfWeek)
    }
}
