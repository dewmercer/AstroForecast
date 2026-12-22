// AstroForecastKit/Sources/AstroForecastKit/Forecast/ForecastModels.swift
//
// Purpose:
//   The forecast's result types: each scored hour, each night's scores and best windows, and the rule
//   for which night the app shows by default.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// One dark hour, scored: its weather, seeing, transparency, Sun and Moon, and both scores.
public struct HourForecast: Sendable, Equatable, Identifiable {
    /// Hours are identified by their start time.
    public var id: Date { time }
    /// The start of the hour.
    public var time: Date
    /// The hour's forecast weather.
    public var weather: WeatherHour
    /// The hour's seeing estimate.
    public var seeing: SeeingEstimate
    /// The hour's transparency.
    public var transparency: Rating
    /// Whether dew is likely on optics (`DewModel`).
    public var dewRisk: Bool
    /// The Sun's altitude at the middle of the hour, degrees.
    public var sunAltitude: Double
    /// The Moon's altitude at the middle of the hour, degrees.
    public var moonAltitude: Double
    /// The Moon's illuminated fraction, 0...1.
    public var moonIllumination: Double
    /// The planetary score.
    public var planetary: Score
    /// The deep-sky score.
    public var deepSky: Score
    /// Aerosol optical depth (smoke, dust, haze) from CAMS, or nil when unavailable.
    public var aerosolOpticalDepth: Double?

    /// Creates a scored hour.
    /// - Parameters:
    ///   - time: The start of the hour.
    ///   - weather: Its weather.
    ///   - seeing: Its seeing.
    ///   - transparency: Its transparency.
    ///   - dewRisk: Whether dew is likely.
    ///   - sunAltitude: The Sun's altitude, degrees.
    ///   - moonAltitude: The Moon's altitude, degrees.
    ///   - moonIllumination: The Moon's illuminated fraction, 0...1.
    ///   - planetary: The planetary score.
    ///   - deepSky: The deep-sky score.
    ///   - aerosolOpticalDepth: The AOD, or nil.
    public init(time: Date, weather: WeatherHour, seeing: SeeingEstimate, transparency: Rating,
                dewRisk: Bool, sunAltitude: Double, moonAltitude: Double, moonIllumination: Double,
                planetary: Score, deepSky: Score, aerosolOpticalDepth: Double? = nil) {
        self.time = time
        self.weather = weather
        self.seeing = seeing
        self.transparency = transparency
        self.dewRisk = dewRisk
        self.sunAltitude = sunAltitude
        self.moonAltitude = moonAltitude
        self.moonIllumination = moonIllumination
        self.planetary = planetary
        self.deepSky = deepSky
        self.aerosolOpticalDepth = aerosolOpticalDepth
    }
}

/// How much to trust a forecast: normal, or low (the models disagree, or the data is far out or incomplete).
public enum Confidence: Sendable {
    /// The usual trust.
    case normal
    /// The models disagree, or the data is far out or incomplete.
    case low
}

/// One of a night's two scores: its rating, the window it comes from, and what limited it.
public struct NightScore: Sendable, Equatable {
    /// The night's rating.
    public var rating: Rating
    /// The hours the rating comes from; nil when the night has no score.
    public var window: DateInterval?
    /// What held the night down.
    public var limitingFactor: LimitingFactor

    /// Creates a night score.
    /// - Parameters:
    ///   - rating: The rating.
    ///   - window: Its window, or nil.
    ///   - limitingFactor: What limited it.
    public init(rating: Rating, window: DateInterval?, limitingFactor: LimitingFactor) {
        self.rating = rating
        self.window = window
        self.limitingFactor = limitingFactor
    }
}

/// One night's forecast: its dark window, scored hours, both night scores, confidence and the Moon.
public struct NightForecast: Sendable, Equatable, Identifiable {
    /// Nights are identified by when their window starts.
    public var id: Date { window.start }
    /// The night's noon-to-noon window and its dark hours.
    public var window: NightWindow
    /// The dark hours that have weather data.
    public var hours: [HourForecast]
    /// The night's planetary score.
    public var planetary: NightScore
    /// The night's deep-sky score.
    public var deepSky: NightScore
    /// Confidence in the cloud forecast.
    public var confidence: Confidence
    /// Confidence in the seeing (low without upper-air data).
    public var seeingConfidence: Confidence
    /// The Moon's illuminated fraction at local midnight, 0...1.
    public var moonIlluminationAtMidnight: Double
    /// Moon rises and sets across the whole noon-to-noon window.
    public var moon: MoonNight
    /// The global models' mean cloud spread over the dark hours, in percentage points (`ModelSpread`); nil
    /// when unknown.
    public var cloudSpread: Double?

    /// The models disagree enough on cloud that the night is low confidence.
    public var modelsDisagree: Bool { (cloudSpread ?? 0) >= ModelSpread.disagreement }

    /// Creates a night.
    /// - Parameters:
    ///   - window: The night's window.
    ///   - hours: The dark hours with weather data.
    ///   - planetary: The planetary score.
    ///   - deepSky: The deep-sky score.
    ///   - confidence: Confidence in the cloud forecast.
    ///   - seeingConfidence: Confidence in the seeing.
    ///   - moonIlluminationAtMidnight: The Moon's illumination at midnight, 0...1.
    ///   - moon: The Moon's rises and sets.
    ///   - cloudSpread: The models' mean cloud spread, or nil.
    public init(window: NightWindow, hours: [HourForecast], planetary: NightScore, deepSky: NightScore,
                confidence: Confidence, seeingConfidence: Confidence, moonIlluminationAtMidnight: Double,
                moon: MoonNight, cloudSpread: Double? = nil) {
        self.window = window
        self.hours = hours
        self.planetary = planetary
        self.deepSky = deepSky
        self.confidence = confidence
        self.seeingConfidence = seeingConfidence
        self.moonIlluminationAtMidnight = moonIlluminationAtMidnight
        self.moon = moon
        self.cloudSpread = cloudSpread
    }
}

/// Picking the night to show by default.
extension NightForecast {
    /// The selected night if it is listed and has dark hours, else tonight, or the first night with
    /// dark hours when tonight has none. `nil` when no night has dark hours.
    /// - Parameters:
    ///   - id: The night the user selected, or nil.
    ///   - nights: The nights, earliest first.
    /// - Returns: The night to show, or nil.
    public static func defaultNight(selected id: NightForecast.ID?, in nights: [NightForecast]) -> NightForecast? {
        let selectable = nights.filter { !$0.hours.isEmpty }
        return selectable.first { $0.id == id } ?? selectable.first
    }
}
