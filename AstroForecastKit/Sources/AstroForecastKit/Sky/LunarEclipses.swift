// AstroForecastKit/Sources/AstroForecastKit/Sky/LunarEclipses.swift
//
// Purpose:
//   Finds umbral lunar eclipses (partial and total) in a span of time from the Moon's distance to the
//   centre of Earth's shadow, with their contact times.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// One umbral lunar eclipse and its contact times.
public struct LunarEclipse: Sendable, Equatable {
    /// Partial (the Moon partly in the umbra) or total (wholly in it).
    public enum Kind: Sendable, Equatable {
        /// The Moon is partly in the umbra.
        case partial
        /// The Moon is wholly in the umbra.
        case total
    }
    /// Partial or total.
    public var kind: Kind
    /// When the Moon first and last touches the umbra.
    public var partialStart: Date
    /// The moment of greatest eclipse.
    public var greatest: Date
    /// When the Moon last touches the umbra.
    public var partialEnd: Date
    /// When the Moon is wholly inside the umbra; nil for a partial eclipse.
    public var totality: DateInterval?

    /// Creates an eclipse.
    /// - Parameters:
    ///   - kind: Partial or total.
    ///   - partialStart: When the Moon first touches the umbra.
    ///   - greatest: The moment of greatest eclipse.
    ///   - partialEnd: When it last touches the umbra.
    ///   - totality: The total phase, or nil for a partial eclipse.
    public init(kind: Kind, partialStart: Date, greatest: Date, partialEnd: Date, totality: DateInterval?) {
        self.kind = kind
        self.partialStart = partialStart
        self.greatest = greatest
        self.partialEnd = partialEnd
        self.totality = totality
    }

    /// From first to last contact with the umbra.
    public var partialPhase: DateInterval { DateInterval(start: partialStart, end: partialEnd) }
}

/// Umbral (partial and total) lunar eclipses, found from the Moon's distance to the centre of Earth's shadow.
/// Penumbral eclipses are too faint to be worth listing.
public enum LunarEclipses {
    /// Eclipses whose greatest moment falls in `interval`, in time order.
    /// - Parameter interval: The span to search.
    /// - Returns: The eclipses, earliest first.
    public static func eclipses(in interval: DateInterval) -> [LunarEclipse] {
        let step: TimeInterval = 3600
        var found: [LunarEclipse] = []
        var previous = (interval.start.addingTimeInterval(-step), separation(at: interval.start.addingTimeInterval(-step)).distance)
        var current = (interval.start, separation(at: interval.start).distance)
        while current.0 <= interval.end {
            let nextDate = current.0.addingTimeInterval(step)
            let next = separation(at: nextDate).distance
            // A local minimum near the shadow: refine it, then check the Moon reaches the umbra.
            if current.1 <= previous.1, current.1 < next, current.1 < 2 {
                if let eclipse = eclipse(near: previous.0, nextDate), interval.contains(eclipse.greatest) {
                    found.append(eclipse)
                }
            }
            previous = current
            current = (nextDate, next)
        }
        return found
    }

    /// The Moon's distance from the shadow's centre, and the umbra's and the Moon's radii, in degrees.
    /// - Parameter date: The instant.
    /// - Returns: The distance and the two radii, in degrees.
    private static func separation(at date: Date) -> (distance: Double, umbra: Double, moon: Double) {
        let jd = AstroMath.julianDay(date)
        let moon = Lunar.position(julianDay: jd)
        let sun = Solar.position(julianDay: jd)
        let shadow = Equatorial(
            rightAscension: AstroMath.normalized(sun.equatorial.rightAscension + 180),
            declination: -sun.equatorial.declination
        )
        let r = AstroMath.radians
        let cosine = sin(r(moon.equatorial.declination)) * sin(r(shadow.declination))
            + cos(r(moon.equatorial.declination)) * cos(r(shadow.declination))
            * cos(r(moon.equatorial.rightAscension - shadow.rightAscension))
        let distance = AstroMath.degrees(acos(min(1, max(-1, cosine))))
        let moonParallax = AstroMath.degrees(asin(6378.14 / moon.distance))
        let sunParallax = 8.794 / 3600 / sun.distance
        let sunRadius = 959.63 / 3600 / sun.distance
        // Danjon's 1.02 enlargement for the atmosphere, as NASA's eclipse tables use.
        let umbra = 1.02 * (moonParallax + sunParallax - sunRadius)
        let moonRadius = 0.272481 * moonParallax
        return (distance, umbra, moonRadius)
    }

    /// The eclipse, if any, around the closest approach of the Moon to the shadow's centre between two instants.
    /// - Parameters:
    ///   - start: The start of the span searched.
    ///   - end: Its end.
    /// - Returns: The eclipse, or nil when the Moon misses the umbra.
    private static func eclipse(near start: Date, _ end: Date) -> LunarEclipse? {
        // Golden-section search for the closest approach.
        var (a, b) = (start.timeIntervalSince1970, end.timeIntervalSince1970)
        let ratio = (sqrt(5.0) - 1) / 2
        while b - a > 10 {
            let c = b - ratio * (b - a), d = a + ratio * (b - a)
            if separation(at: Date(timeIntervalSince1970: c)).distance < separation(at: Date(timeIntervalSince1970: d)).distance {
                b = d
            } else {
                a = c
            }
        }
        let greatest = Date(timeIntervalSince1970: (a + b) / 2)
        let middle = separation(at: greatest)
        guard middle.distance < middle.umbra + middle.moon else { return nil }
        let touching = { (date: Date) -> Bool in let s = separation(at: date); return s.distance < s.umbra + s.moon }
        let inside = { (date: Date) -> Bool in let s = separation(at: date); return s.distance < s.umbra - s.moon }
        let partialStart = boundary(from: greatest, by: -1, while: touching)
        let partialEnd = boundary(from: greatest, by: 1, while: touching)
        var totality: DateInterval?
        if middle.distance < middle.umbra - middle.moon {
            totality = DateInterval(
                start: boundary(from: greatest, by: -1, while: inside), end: boundary(from: greatest, by: 1, while: inside)
            )
        }
        return LunarEclipse(kind: totality == nil ? .partial : .total, partialStart: partialStart, greatest: greatest,
                            partialEnd: partialEnd, totality: totality)
    }

    /// The last moment, stepping from `date` in `direction`, at which `condition` still holds (to a few seconds).
    /// - Parameters:
    ///   - date: Where to start (where `condition` holds).
    ///   - direction: −1 to step back in time, +1 forward.
    ///   - condition: The test that must hold.
    /// - Returns: The last instant at which it holds.
    private static func boundary(from date: Date, by direction: Double, while condition: (Date) -> Bool) -> Date {
        var inner = date, outer = date
        repeat {
            inner = outer
            outer = outer.addingTimeInterval(direction * 15 * 60)
        } while condition(outer)
        while abs(outer.timeIntervalSince(inner)) > 5 {
            let middle = Date(timeIntervalSince1970: (inner.timeIntervalSince1970 + outer.timeIntervalSince1970) / 2)
            if condition(middle) { inner = middle } else { outer = middle }
        }
        return inner
    }
}
