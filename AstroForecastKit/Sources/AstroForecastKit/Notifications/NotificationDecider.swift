// AstroForecastKit/Sources/AstroForecastKit/Notifications/NotificationDecider.swift
//
// Purpose:
//   The evening alert rule and the decision whether tonight (or the week's best night) is worth an
//   alert, shared by every platform's notification code.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Which score an alert watches.
public enum ScoreKind: String, Codable, Sendable, CaseIterable {
    /// The planetary score; the deep-sky score; whichever is better.
    case planetary, deepSky, either
}

/// The user's evening alert settings.
public struct NotificationRule: Codable, Sendable, Equatable {
    /// Whether the alert is on.
    public var enabled: Bool
    /// nil means the current location.
    public var placeID: UUID?
    /// Which score to watch.
    public var scoreKind: ScoreKind
    /// The lowest rating worth an alert.
    public var threshold: Rating
    /// The hour of the evening check, 0–23.
    public var hour: Int
    /// The minute of the evening check.
    public var minute: Int
    /// Also announce the coming week's best night, when it beats tonight.
    public var bestNightOfWeek: Bool

    /// Creates a rule; the defaults are off, either score, Good or better, at 16:00.
    /// - Parameters:
    ///   - enabled: Whether the alert is on.
    ///   - placeID: The place, or nil for the current location.
    ///   - scoreKind: Which score.
    ///   - threshold: The lowest rating worth an alert.
    ///   - hour: The check's hour.
    ///   - minute: The check's minute.
    ///   - bestNightOfWeek: Also announce the week's best night.
    public init(enabled: Bool = false, placeID: UUID? = nil, scoreKind: ScoreKind = .either,
                threshold: Rating = .good, hour: Int = 16, minute: Int = 0, bestNightOfWeek: Bool = false) {
        self.enabled = enabled
        self.placeID = placeID
        self.scoreKind = scoreKind
        self.threshold = threshold
        self.hour = hour
        self.minute = minute
        self.bestNightOfWeek = bestNightOfWeek
    }

    /// The JSON keys.
    private enum CodingKeys: String, CodingKey {
        case enabled, placeID, scoreKind, threshold, hour, minute, bestNightOfWeek
    }

    /// Rules saved before `bestNightOfWeek` existed decode with it off.
    /// - Parameter decoder: The decoder.
    /// - Throws: `DecodingError` when a required key is missing or malformed.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            enabled: try c.decode(Bool.self, forKey: .enabled),
            placeID: try c.decodeIfPresent(UUID.self, forKey: .placeID),
            scoreKind: try c.decode(ScoreKind.self, forKey: .scoreKind),
            threshold: try c.decode(Rating.self, forKey: .threshold),
            hour: try c.decode(Int.self, forKey: .hour),
            minute: try c.decode(Int.self, forKey: .minute),
            bestNightOfWeek: try c.decodeIfPresent(Bool.self, forKey: .bestNightOfWeek) ?? false
        )
    }
}

/// An alert to send: which score qualified, its rating and window, and the key that stops it repeating.
public struct NotificationDecision: Sendable, Equatable {
    /// `.planetary` or `.deepSky`, never `.either`.
    public var kind: ScoreKind
    /// The qualifying rating.
    public var rating: Rating
    /// The best window.
    public var window: DateInterval
    /// The key recorded once sent, so the night is announced only once.
    public var nightKey: String
    /// The night's evening date (year, month, day, in the place's zone).
    public var eveningDate: DateComponents

    /// Creates a decision.
    /// - Parameters:
    ///   - kind: The qualifying score.
    ///   - rating: Its rating.
    ///   - window: Its window.
    ///   - nightKey: The once-only key.
    ///   - eveningDate: The night's evening date.
    public init(kind: ScoreKind, rating: Rating, window: DateInterval, nightKey: String,
                eveningDate: DateComponents = DateComponents()) {
        self.kind = kind
        self.rating = rating
        self.window = window
        self.nightKey = nightKey
        self.eveningDate = eveningDate
    }
}

/// Decides whether to send the evening alert.
public enum NotificationDecider {
    /// A qualifying score needs a window at least this long: two hours.
    private static let minimumWindowDuration: TimeInterval = 7200

    /// Tonight's alert, if the rule is on, tonight qualifies and it hasn't been announced.
    /// - Parameters:
    ///   - tonight: Tonight's forecast.
    ///   - placeID: The place's id, for the once-only key.
    ///   - rule: The alert rule.
    ///   - alreadySent: The keys of alerts already sent.
    /// - Returns: The alert, or nil.
    public static func decide(tonight: NightForecast, placeID: UUID, rule: NotificationRule,
                              alreadySent: Set<String>) -> NotificationDecision? {
        guard rule.enabled else { return nil }
        let nightKey = "\(placeID.uuidString)-" + dateKey(tonight.window.eveningDate)
        guard !alreadySent.contains(nightKey) else { return nil }
        return candidate(tonight, rule: rule, nightKey: nightKey)
    }

    /// The coming week's best night for the rule, when the rule asks for it: the night after tonight with the
    /// highest qualifying rating (the earliest on a tie), if that beats tonight. Nights with low confidence are
    /// too uncertain to announce. Each best night is announced once (its key is "best-<place>-<date>").
    /// - Parameters:
    ///   - nights: The nights, tonight first.
    ///   - placeID: The place's id.
    ///   - rule: The alert rule.
    ///   - alreadySent: The keys of alerts already sent.
    /// - Returns: The best-night alert, or nil.
    public static func bestNight(nights: [NightForecast], placeID: UUID, rule: NotificationRule,
                                 alreadySent: Set<String>) -> NotificationDecision? {
        guard rule.enabled, rule.bestNightOfWeek, let tonight = nights.first else { return nil }
        let tonightRating = candidate(tonight, rule: rule, nightKey: "")?.rating
        var best: NotificationDecision?
        for night in nights.dropFirst() {
            let key = "best-\(placeID.uuidString)-" + dateKey(night.window.eveningDate)
            guard let decision = candidate(night, rule: rule, nightKey: key, confidentOnly: true) else { continue }
            if best.map({ decision.rating > $0.rating }) ?? true { best = decision }
        }
        guard let best, tonightRating.map({ best.rating > $0 }) ?? true, !alreadySent.contains(best.nightKey) else {
            return nil
        }
        return best
    }

    /// - Parameter date: An evening date.
    /// - Returns: It as "yyyy-MM-dd".
    private static func dateKey(_ date: DateComponents) -> String {
        String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
    }

    /// The night's better qualifying score for the rule: at or above the threshold with a window of two hours.
    /// - Parameters:
    ///   - night: The night.
    ///   - rule: The alert rule.
    ///   - nightKey: The key to put on the decision.
    ///   - confidentOnly: True to skip scores with low confidence.
    /// - Returns: The better qualifying score as a decision, or nil.
    private static func candidate(_ night: NightForecast, rule: NotificationRule, nightKey: String,
                                  confidentOnly: Bool = false) -> NotificationDecision? {
        /// One score as a decision, if it qualifies.
        /// - Parameters:
        ///   - kind: Which score it is.
        ///   - score: The score.
        ///   - confidence: How much the score can be trusted.
        /// - Returns: The decision, or nil when the score doesn't qualify.
        func candidate(_ kind: ScoreKind, _ score: NightScore, _ confidence: Confidence) -> NotificationDecision? {
            guard score.rating >= rule.threshold, !(confidentOnly && confidence == .low),
                  let window = score.window, window.duration >= minimumWindowDuration else { return nil }
            return NotificationDecision(kind: kind, rating: score.rating, window: window, nightKey: nightKey,
                                        eveningDate: night.window.eveningDate)
        }

        let planetary = candidate(.planetary, night.planetary, night.seeingConfidence)
        let deepSky = candidate(.deepSky, night.deepSky, night.confidence)
        switch rule.scoreKind {
        case .planetary: return planetary
        case .deepSky: return deepSky
        case .either:
            guard let planetary else { return deepSky }
            guard let deepSky else { return planetary }
            return deepSky.rating > planetary.rating ? deepSky : planetary
        }
    }
}
