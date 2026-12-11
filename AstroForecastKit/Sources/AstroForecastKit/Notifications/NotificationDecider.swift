import Foundation

public enum ScoreKind: String, Codable, Sendable, CaseIterable {
    case planetary, deepSky, either
}

public struct NotificationRule: Codable, Sendable, Equatable {
    public var enabled: Bool
    /// nil means the current location.
    public var placeID: UUID?
    public var scoreKind: ScoreKind
    public var threshold: Rating
    public var hour: Int
    public var minute: Int
    /// Also announce the coming week's best night, when it beats tonight.
    public var bestNightOfWeek: Bool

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

    private enum CodingKeys: String, CodingKey {
        case enabled, placeID, scoreKind, threshold, hour, minute, bestNightOfWeek
    }

    /// Rules saved before `bestNightOfWeek` existed decode with it off.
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

public struct NotificationDecision: Sendable, Equatable {
    /// `.planetary` or `.deepSky`, never `.either`.
    public var kind: ScoreKind
    public var rating: Rating
    public var window: DateInterval
    public var nightKey: String
    /// The night's evening date (year, month, day, in the place's zone).
    public var eveningDate: DateComponents

    public init(kind: ScoreKind, rating: Rating, window: DateInterval, nightKey: String,
                eveningDate: DateComponents = DateComponents()) {
        self.kind = kind
        self.rating = rating
        self.window = window
        self.nightKey = nightKey
        self.eveningDate = eveningDate
    }
}

public enum NotificationDecider {
    private static let minimumWindowDuration: TimeInterval = 7200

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

    private static func dateKey(_ date: DateComponents) -> String {
        String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
    }

    /// The night's better qualifying score for the rule: at or above the threshold with a window of two hours.
    private static func candidate(_ night: NightForecast, rule: NotificationRule, nightKey: String,
                                  confidentOnly: Bool = false) -> NotificationDecision? {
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
