// AstroForecastKit/Sources/AstroForecastKit/Forecast/ForecastBuilder.swift
//
// Purpose:
//   Builds the nights the app shows from a fetched forecast: scores each dark hour, groups hours into
//   nights, rates each night by its observation windows, and sets each night's confidence.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Turns a forecast bundle into scored nights.
public enum ForecastBuilder {
    /// The coming nights, each with its scored dark hours and night scores.
    /// - Parameters:
    ///   - bundle: The fetched forecast.
    ///   - coordinate: The place.
    ///   - now: The current time; hours that ended over an hour ago are dropped.
    ///   - nightCount: How many nights to build; seven by default.
    ///   - options: How hours and nights are scored.
    /// - Returns: The nights, earliest first.
    public static func build(
        _ bundle: ForecastBundle, coordinate: Coordinate, now: Date, nightCount: Int = 7,
        options: ScoringOptions = ScoringOptions()
    ) -> [NightForecast] {
        let weatherByTime = Dictionary(
            bundle.weather.hours.map { ($0.time, $0) }, uniquingKeysWith: { first, _ in first }
        )
        let cutoff = now.addingTimeInterval(-3600)
        let windows = upcomingNights(now: now, count: nightCount, timeZone: bundle.weather.timeZone, coordinate: coordinate)
        return windows.enumerated().map { index, window in
            let hours = window.darkHours.compactMap { time -> HourForecast? in
                guard time >= cutoff, let weather = weatherByTime[time] else { return nil }
                return hourForecast(
                    weather, previous: weatherByTime[time.addingTimeInterval(-3600)],
                    aerosol: bundle.aerosol[time], coordinate: coordinate, options: options
                )
            }
            let spreads = hours.compactMap { bundle.cloudSpread[$0.time] }
            let spread = spreads.isEmpty ? nil : spreads.reduce(0, +) / Double(spreads.count)
            return night(
                window: window, hours: hours, index: index, coordinate: coordinate, cloudSpread: spread,
                rating: options.night
            )
        }
    }

    /// `count` nights starting with the one still to come or in progress. The noon-to-noon block
    /// containing `now` is skipped once it is past its midnight with no dark hour left, so from
    /// sunrise to noon the first night is the coming evening rather than the one just ended.
    /// (The midnight check keeps a night with no dark hours, under the midnight sun, in the afternoon.)
    /// - Parameters:
    ///   - now: The current time.
    ///   - count: How many nights.
    ///   - timeZone: The place's time zone.
    ///   - coordinate: The place.
    /// - Returns: The night windows, earliest first.
    private static func upcomingNights(
        now: Date, count: Int, timeZone: TimeZone, coordinate: Coordinate
    ) -> [NightWindow] {
        let windows = NightCalendar.nights(containing: now, count: count + 1, timeZone: timeZone, coordinate: coordinate)
        guard let first = windows.first else { return [] }
        let midnight = first.start.addingTimeInterval(first.end.timeIntervalSince(first.start) / 2)
        let isOver = now >= midnight && !first.darkHours.contains { $0 >= now }
        return Array(windows.dropFirst(isOver ? 1 : 0).prefix(count))
    }

    /// Scores one hour: seeing, transparency, the Sun and Moon, dew, and both scores.
    /// - Parameters:
    ///   - weather: The hour's weather.
    ///   - previous: The hour before, for the seeing model's cooling term.
    ///   - aerosol: The hour's AOD, or nil.
    ///   - coordinate: The place.
    ///   - options: How the hour is scored.
    /// - Returns: The scored hour.
    private static func hourForecast(
        _ weather: WeatherHour, previous: WeatherHour?, aerosol: Double?, coordinate: Coordinate,
        options: ScoringOptions
    ) -> HourForecast {
        let time = weather.time
        let seeing = SeeingModel.estimate(weather, previous: previous)
        let transparency = TransparencyModel.rating(weather, aerosolOpticalDepth: aerosol)
        let sun = Solar.altitude(at: time, coordinate: coordinate)
        let moon = Lunar.altitude(at: time, coordinate: coordinate)
        let illumination = Lunar.illumination(at: time)
        let darkness = Scoring.darkness(
            sunAltitude: sun, moonAltitude: moon, moonIllumination: illumination, ignoreMoon: options.ignoreMoon
        )
        return HourForecast(
            time: time, weather: weather, seeing: seeing, transparency: transparency,
            dewRisk: DewModel.isRisk(weather), sunAltitude: sun, moonAltitude: moon,
            moonIllumination: illumination,
            planetary: Scoring.planetary(
                cloud: weather.cloudCover, sunAltitude: sun, seeing: seeing, transparency: transparency,
                aerosolOpticalDepth: aerosol
            ),
            deepSky: Scoring.deepSky(
                cloud: weather.cloudCover, transparency: transparency, darkness: darkness, aerosolOpticalDepth: aerosol,
                bortle: options.bortle
            ),
            aerosolOpticalDepth: aerosol
        )
    }

    /// Assembles one night: its scores, confidence (lower from the fourth night, seeing from the third, or when
    /// the models disagree) and Moon.
    /// - Parameters:
    ///   - window: The night's window.
    ///   - hours: Its scored dark hours.
    ///   - index: Its position from tonight (0).
    ///   - coordinate: The place.
    ///   - cloudSpread: The models' mean cloud spread over its hours, or nil.
    ///   - rating: Which hours rate the night.
    /// - Returns: The night.
    private static func night(
        window: NightWindow, hours: [HourForecast], index: Int, coordinate: Coordinate, cloudSpread: Double?,
        rating: NightRatingOptions
    ) -> NightForecast {
        // Later nights are less certain; so is any night the global models disagree on.
        let disagree = (cloudSpread ?? 0) >= ModelSpread.disagreement
        let deepSky = window.darkness == .none
            ? NightScore(rating: .bad, window: nil, limitingFactor: .twilight)
            : nightScore(hours, \.deepSky, options: rating,
                         twilightAltitude: NightRatingOptions.deepSkyTwilightAltitude, timeZone: window.timeZone)
        let planetary = nightScore(hours, \.planetary, options: rating,
                                   twilightAltitude: NightRatingOptions.planetaryTwilightAltitude, timeZone: window.timeZone)
        return NightForecast(
            window: window,
            hours: hours,
            planetary: planetary,
            deepSky: deepSky,
            confidence: index < 3 && !disagree ? .normal : .low,
            seeingConfidence: index < 2 && !disagree ? .normal : .low,
            moonIlluminationAtMidnight: Lunar.illumination(at: window.start.addingTimeInterval(12 * 3600)),
            moon: Lunar.riseAndSet(in: DateInterval(start: window.start, end: window.end), coordinate: coordinate),
            cloudSpread: cloudSpread
        )
    }

    /// The night's score from the hours `options` rate, taking each observation window on its own (the whole
    /// night with none) and keeping the best: the highest rating, then the longer best window, then the
    /// earlier. Twilight is left out when ignored (the Sun at or above `twilightAltitude`). With one consecutive
    /// hour a window's score is its best window (`BestWindow.find`); with more, its best average over that many
    /// consecutive hours (`BestWindow.bestAverage`), so a shorter window has none. With no score in any window
    /// the night is Bad, limited by twilight when a window had one before twilight was left out, else by
    /// having no observing window.
    /// - Parameters:
    ///   - hours: The night's scored hours, earliest first.
    ///   - score: Which score to rate (planetary or deep sky).
    ///   - options: The observing options; the defaults rate the whole night.
    ///   - twilightAltitude: The Sun altitude from which an hour counts as twilight, degrees.
    ///   - timeZone: The place's time zone, for the windows' hours.
    /// - Returns: The night score.
    static func nightScore(
        _ hours: [HourForecast], _ score: KeyPath<HourForecast, Score>,
        options: NightRatingOptions = NightRatingOptions(), twilightAltitude: Double = -18,
        timeZone: TimeZone = TimeZone(identifier: "UTC")!
    ) -> NightScore {
        guard !hours.isEmpty else { return NightScore(rating: .bad, window: nil, limitingFactor: .none) }
        /// One window's best rating and span, or nil when it has none.
        /// - Parameter hours: The window's hours, earliest first.
        /// - Returns: The best rating and its span, or nil.
        func best(_ hours: [HourForecast]) -> (rating: Rating, interval: DateInterval)? {
            let series = hours.map { (time: $0.time, rating: $0[keyPath: score].rating) }
            return options.consecutiveHours <= 1
                ? BestWindow.find(series)
                : BestWindow.bestAverage(series, length: options.consecutiveHours)
        }
        let windows = options.hoursByWindow(hours, time: \.time, timeZone: timeZone)
        let rated = options.ignoreTwilight ? windows.map { $0.filter { $0.sunAltitude < twilightAltitude } } : windows
        let candidates = rated.compactMap(best)
        guard let best = candidates.dropFirst().reduce(candidates.first, { current, next in
            guard let current else { return next }
            if next.rating != current.rating { return next.rating > current.rating ? next : current }
            if next.interval.duration != current.interval.duration {
                return next.interval.duration > current.interval.duration ? next : current
            }
            return next.interval.start < current.interval.start ? next : current
        }) else {
            let factor: LimitingFactor = options.ignoreTwilight && windows.contains { best($0) != nil }
                ? .twilight : .noObservingWindow
            return NightScore(rating: .bad, window: nil, limitingFactor: factor)
        }
        let inWindow = hours.filter { $0.time >= best.interval.start && $0.time < best.interval.end }
        // The best hours: the highest-rated, and of those the clearest, so a clear hour held back by seeing
        // is not reported as the cloud of the rest of a Bad night.
        let top = inWindow.map { $0[keyPath: score].rating }.max()
        let topHours = inWindow.filter { $0[keyPath: score].rating == top }
        let clearest = topHours.map { $0.weather.cloudCover }.min()
        let factors = topHours.filter { $0.weather.cloudCover == clearest }.map { $0[keyPath: score].limitingFactor }
        return NightScore(rating: best.rating, window: best.interval, limitingFactor: mostFrequent(factors))
    }

    /// The most frequent kind of factor, reported with its most severe value among those hours (the
    /// highest cloud %, AOD, jet or gust speed, or Moon %), so a Poor night never reads "Cloud 25%".
    /// Ties go to the kind that occurs first. Kinds are counted across values, so smoke at AOD 0.6,
    /// 0.7 and 0.8 counts as three hours of one factor.
    /// - Parameter factors: The limiting factors of the window's hours.
    /// - Returns: The factor to show, or `.none` with no hours.
    private static func mostFrequent(_ factors: [LimitingFactor]) -> LimitingFactor {
        var counts: [(factor: LimitingFactor, count: Int)] = []
        for factor in factors {
            if let i = counts.firstIndex(where: { $0.factor.isSameKind(as: factor) }) {
                counts[i].count += 1
                if factor.severity > counts[i].factor.severity { counts[i].factor = factor }
            } else {
                counts.append((factor, 1))
            }
        }
        var best: (factor: LimitingFactor, count: Int)?
        for entry in counts where entry.count > (best?.count ?? 0) { best = entry }
        return best?.factor ?? .none
    }
}

/// How severe a limiting factor is, for picking the night's reason.
private extension LimitingFactor {
    /// How bad the factor's value is, for comparing hours of the same kind; 0 for kinds without one.
    var severity: Double {
        switch self {
        case .cloud(let percent): Double(percent)
        case .jetStream(let speed), .gusts(let speed): Double(speed)
        case .haze(let opticalDepth): opticalDepth
        case .moon(let percent): Double(percent)
        case .lightPollution(let bortle): Double(bortle)
        case .seeing, .cooling, .transparency, .twilight, .noObservingWindow, .none: 0
        }
    }

    /// Whether two factors are the same kind, ignoring their values.
    /// - Parameter other: The other factor.
    /// - Returns: True for the same case.
    func isSameKind(as other: LimitingFactor) -> Bool {
        switch (self, other) {
        case (.cloud, .cloud), (.seeing, .seeing), (.jetStream, .jetStream), (.gusts, .gusts), (.cooling, .cooling),
             (.transparency, .transparency),
             (.haze, .haze), (.twilight, .twilight), (.moon, .moon), (.lightPollution, .lightPollution),
             (.noObservingWindow, .noObservingWindow), (.none, .none):
            true
        default:
            false
        }
    }
}
