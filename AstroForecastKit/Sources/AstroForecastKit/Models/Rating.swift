import Foundation

public enum Rating: Int, Codable, Comparable, CaseIterable, Sendable {
    case bad = 1, poor, fair, good, excellent

    /// Rounds half up and clamps to 1...5. Non-finite input yields `.bad`.
    public init(clamping value: Double) {
        guard value.isFinite else { self = .bad; return }
        let rounded = (value + 0.5).rounded(.down)
        let clamped = min(5, max(1, rounded))
        self = Rating(rawValue: Int(clamped))!
    }

    public static func < (lhs: Rating, rhs: Rating) -> Bool { lhs.rawValue < rhs.rawValue }

    public static func - (r: Rating, n: Int) -> Rating { shifted(r, by: -n) }
    public static func + (r: Rating, n: Int) -> Rating { shifted(r, by: n) }

    private static func shifted(_ r: Rating, by n: Int) -> Rating {
        Rating(rawValue: min(5, max(1, r.rawValue + n)))!
    }
}
