import Foundation

/// The Moon rising above or setting below the horizon.
public struct MoonEvent: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case rise, set
    }

    public var kind: Kind
    public var time: Date

    public init(kind: Kind, time: Date) {
        self.kind = kind
        self.time = time
    }
}

/// The Moon over one night window: whether it is up at the start, its rises and sets in order,
/// and how much of it is lit while it is up.
public struct MoonNight: Sendable, Equatable {
    /// Whether the Moon is above the horizon at the start of the window.
    public var isUpAtStart: Bool
    /// Rises and sets inside the window, in time order (0, 1 or 2 at most latitudes).
    public var events: [MoonEvent]
    /// Mean illuminated fraction, 0...1, while the Moon is above the horizon in the window;
    /// nil when it never is.
    public var illumination: Double?

    public init(isUpAtStart: Bool, events: [MoonEvent], illumination: Double?) {
        self.isUpAtStart = isUpAtStart
        self.events = events
        self.illumination = illumination
    }

    /// Up for the whole window: no events and up at the start.
    public var isUpAllNight: Bool { events.isEmpty && isUpAtStart }
    /// Below the horizon for the whole window.
    public var isDownAllNight: Bool { events.isEmpty && !isUpAtStart }

    /// Whether the Moon is above the horizon at `date`, from the last event at or before it.
    public func isUp(at date: Date) -> Bool {
        guard let last = events.last(where: { $0.time <= date }) else { return isUpAtStart }
        return last.kind == .rise
    }

    /// Whether the Moon is above the horizon at any moment of `interval`.
    public func isUp(during interval: DateInterval) -> Bool {
        isUp(at: interval.start) || events.contains { $0.time > interval.start && $0.time < interval.end }
    }

    /// The first event strictly after `date`.
    public func nextEvent(after date: Date) -> MoonEvent? {
        events.first { $0.time > date }
    }
}

extension Lunar {
    /// The altitude of the Moon's centre, as `altitude(at:coordinate:)` gives it, at rise and set: about −0.83°.
    ///
    /// Meeus's standard h0 = 0.7275·π − 0°34′ ≈ +0.125° (ch. 15, π ≈ 0.95°) is a *geocentric* altitude: it folds in
    /// the parallax (π), the semidiameter (0.2725·π) and refraction (34′). `altitude(at:coordinate:)` has already
    /// subtracted the parallax, so the threshold here subtracts it too, leaving −semidiameter − refraction.
    /// Comparing the parallax-corrected altitude with +0.125° would count the parallax twice and put rises about
    /// eight minutes late and sets about seven minutes early at London.
    public static let horizonAltitude = geocentricHorizonAltitude - parallax * cos(AstroMath.radians(geocentricHorizonAltitude))

    /// Meeus's h0 for the Moon, with the horizontal parallax π ≈ 0.95° used by `altitude(at:coordinate:)`.
    static let geocentricHorizonAltitude = 0.7275 * parallax - 34.0 / 60

    private static let riseSetSampleStep: TimeInterval = 600
    private static let riseSetPrecision: TimeInterval = 60

    /// Rises and sets in `interval`, found by sampling the altitude every 10 minutes and bisecting
    /// each crossing of `horizonAltitude` to within a minute.
    public static func riseAndSet(in interval: DateInterval, coordinate: Coordinate) -> MoonNight {
        let altitude = { (date: Date) in Lunar.altitude(at: date, coordinate: coordinate) }
        var times = Array(stride(from: interval.start, to: interval.end, by: riseSetSampleStep))
        times.append(interval.end)
        let samples = times.map { ($0, altitude($0) > horizonAltitude) }

        var events: [MoonEvent] = []
        for (before, after) in zip(samples, samples.dropFirst()) where before.1 != after.1 {
            let time = crossing(from: before.0, to: after.0, wasUp: before.1) {
                altitude($0) > horizonAltitude
            }
            events.append(MoonEvent(kind: after.1 ? .rise : .set, time: time))
        }

        let upTimes = samples.filter(\.1).map(\.0)
        let illumination = upTimes.isEmpty
            ? nil
            : upTimes.map(Lunar.illumination(at:)).reduce(0, +) / Double(upTimes.count)
        return MoonNight(isUpAtStart: samples.first?.1 ?? false, events: events, illumination: illumination)
    }

    /// Bisects between two instants on either side of a crossing until they are within
    /// `riseSetPrecision`, returning the midpoint.
    private static func crossing(from start: Date, to end: Date, wasUp: Bool, isUp: (Date) -> Bool) -> Date {
        var before = start, after = end
        while after.timeIntervalSince(before) > riseSetPrecision {
            let middle = before.addingTimeInterval(after.timeIntervalSince(before) / 2)
            if isUp(middle) == wasUp { before = middle } else { after = middle }
        }
        return before.addingTimeInterval(after.timeIntervalSince(before) / 2)
    }
}
