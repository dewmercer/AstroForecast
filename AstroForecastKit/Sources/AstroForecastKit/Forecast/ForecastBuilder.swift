import Foundation

public enum ForecastBuilder {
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
            return night(window: window, hours: hours, index: index, coordinate: coordinate, cloudSpread: spread)
        }
    }

    /// `count` nights starting with the one still to come or in progress. The noon-to-noon block
    /// containing `now` is skipped once it is past its midnight with no dark hour left, so from
    /// sunrise to noon the first night is the coming evening rather than the one just ended.
    /// (The midnight check keeps a night with no dark hours, under the midnight sun, in the afternoon.)
    private static func upcomingNights(
        now: Date, count: Int, timeZone: TimeZone, coordinate: Coordinate
    ) -> [NightWindow] {
        let windows = NightCalendar.nights(containing: now, count: count + 1, timeZone: timeZone, coordinate: coordinate)
        guard let first = windows.first else { return [] }
        let midnight = first.start.addingTimeInterval(first.end.timeIntervalSince(first.start) / 2)
        let isOver = now >= midnight && !first.darkHours.contains { $0 >= now }
        return Array(windows.dropFirst(isOver ? 1 : 0).prefix(count))
    }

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

    private static func night(
        window: NightWindow, hours: [HourForecast], index: Int, coordinate: Coordinate, cloudSpread: Double?
    ) -> NightForecast {
        // Later nights are less certain; so is any night the global models disagree on.
        let disagree = (cloudSpread ?? 0) >= ModelSpread.disagreement
        let deepSky = window.darkness == .none
            ? NightScore(rating: .bad, window: nil, limitingFactor: .twilight)
            : nightScore(hours, \.deepSky)
        return NightForecast(
            window: window,
            hours: hours,
            planetary: nightScore(hours, \.planetary),
            deepSky: deepSky,
            confidence: index < 3 && !disagree ? .normal : .low,
            seeingConfidence: index < 2 && !disagree ? .normal : .low,
            moonIlluminationAtMidnight: Lunar.illumination(at: window.start.addingTimeInterval(12 * 3600)),
            moon: Lunar.riseAndSet(in: DateInterval(start: window.start, end: window.end), coordinate: coordinate),
            cloudSpread: cloudSpread
        )
    }

    static func nightScore(_ hours: [HourForecast], _ score: KeyPath<HourForecast, Score>) -> NightScore {
        guard let best = BestWindow.find(hours.map { ($0.time, $0[keyPath: score].rating) }) else {
            return NightScore(rating: .bad, window: nil, limitingFactor: .none)
        }
        let factors = hours.filter { $0.time >= best.interval.start && $0.time < best.interval.end }.map { $0[keyPath: score].limitingFactor }
        return NightScore(rating: best.rating, window: best.interval, limitingFactor: mostFrequent(factors))
    }

    /// The most frequent kind of factor, reported with its most severe value among those hours (the
    /// highest cloud %, AOD, jet or gust speed, or Moon %), so a Poor night never reads "Cloud 25%".
    /// Ties go to the kind that occurs first. Kinds are counted across values, so smoke at AOD 0.6,
    /// 0.7 and 0.8 counts as three hours of one factor.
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

private extension LimitingFactor {
    /// How bad the factor's value is, for comparing hours of the same kind; 0 for kinds without one.
    var severity: Double {
        switch self {
        case .cloud(let percent): Double(percent)
        case .jetStream(let speed), .gusts(let speed): Double(speed)
        case .haze(let opticalDepth): opticalDepth
        case .moon(let percent): Double(percent)
        case .lightPollution(let bortle): Double(bortle)
        case .seeing, .cooling, .transparency, .twilight, .none: 0
        }
    }

    func isSameKind(as other: LimitingFactor) -> Bool {
        switch (self, other) {
        case (.cloud, .cloud), (.seeing, .seeing), (.jetStream, .jetStream), (.gusts, .gusts), (.cooling, .cooling),
             (.transparency, .transparency),
             (.haze, .haze), (.twilight, .twilight), (.moon, .moon), (.lightPollution, .lightPollution),
             (.none, .none):
            true
        default:
            false
        }
    }
}
