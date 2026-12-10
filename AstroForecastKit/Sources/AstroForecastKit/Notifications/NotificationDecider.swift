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

    public init(enabled: Bool = false, placeID: UUID? = nil, scoreKind: ScoreKind = .either,
                threshold: Rating = .good, hour: Int = 16, minute: Int = 0) {
        self.enabled = enabled
        self.placeID = placeID
        self.scoreKind = scoreKind
        self.threshold = threshold
        self.hour = hour
        self.minute = minute
    }
}

public struct NotificationDecision: Sendable, Equatable {
    /// `.planetary` or `.deepSky`, never `.either`.
    public var kind: ScoreKind
    public var rating: Rating
    public var window: DateInterval
    public var nightKey: String

    public init(kind: ScoreKind, rating: Rating, window: DateInterval, nightKey: String) {
        self.kind = kind
        self.rating = rating
        self.window = window
        self.nightKey = nightKey
    }
}

public enum NotificationDecider {
    private static let minimumWindowDuration: TimeInterval = 7200

    public static func decide(tonight: NightForecast, placeID: UUID, rule: NotificationRule,
                              alreadySent: Set<String>) -> NotificationDecision? {
        guard rule.enabled else { return nil }

        let date = tonight.window.eveningDate
        let nightKey = "\(placeID.uuidString)-" + String(
            format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
        guard !alreadySent.contains(nightKey) else { return nil }

        func candidate(_ kind: ScoreKind, _ score: NightScore) -> NotificationDecision? {
            guard score.rating >= rule.threshold,
                  let window = score.window, window.duration >= minimumWindowDuration else { return nil }
            return NotificationDecision(kind: kind, rating: score.rating, window: window, nightKey: nightKey)
        }

        let planetary = candidate(.planetary, tonight.planetary)
        let deepSky = candidate(.deepSky, tonight.deepSky)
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
