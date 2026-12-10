import Foundation

public enum BestWindow {
    private static let hour: TimeInterval = 3600

    /// The best contiguous run of hours: the highest rating reached by a run of at least two
    /// hours, taking the longest such run (earliest on a tie). With no 2-hour run, the best
    /// single hour. A run is only considered down to one step below the best single hour, so
    /// a long stretch of mediocre hours never hides a clearly better single hour
    /// (`[2, 4, 2]` is a 1-hour window rated 4, not a 3-hour window rated 2).
    /// Input must be in chronological order.
    public static func find(_ hours: [(time: Date, rating: Rating)]) -> (rating: Rating, interval: DateInterval)? {
        guard !hours.isEmpty else { return nil }
        let peak = hours.reduce(hours[0]) { $1.rating > $0.rating ? $1 : $0 }
        let floor = Rating(rawValue: max(peak.rating.rawValue - 1, Rating.bad.rawValue))!
        for threshold in Rating.allCases.reversed() where threshold >= floor {
            var best: ArraySlice<(time: Date, rating: Rating)>?
            for run in runs(hours, atLeast: threshold) where run.count >= 2 {
                if run.count > (best?.count ?? 0) { best = run }
            }
            if let best { return (threshold, interval(of: best)) }
        }
        return (peak.rating, DateInterval(start: peak.time, duration: hour))
    }

    private static func runs(
        _ hours: [(time: Date, rating: Rating)], atLeast threshold: Rating
    ) -> [ArraySlice<(time: Date, rating: Rating)>] {
        var result: [ArraySlice<(time: Date, rating: Rating)>] = []
        var startIndex: Int?
        for index in hours.indices {
            let qualifies = hours[index].rating >= threshold
            let continues = index > 0 && hours[index].time.timeIntervalSince(hours[index - 1].time) == hour
            if qualifies {
                if startIndex == nil || !continues {
                    if let s = startIndex { result.append(hours[s..<index]) }
                    startIndex = index
                }
            } else if let s = startIndex {
                result.append(hours[s..<index])
                startIndex = nil
            }
        }
        if let s = startIndex { result.append(hours[s...]) }
        return result
    }

    private static func interval(of run: ArraySlice<(time: Date, rating: Rating)>) -> DateInterval {
        DateInterval(start: run.first!.time, end: run.last!.time.addingTimeInterval(hour))
    }
}
