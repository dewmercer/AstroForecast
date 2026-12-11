import Foundation

public struct HourForecast: Sendable, Equatable, Identifiable {
    public var id: Date { time }
    public var time: Date
    public var weather: WeatherHour
    public var seeing: SeeingEstimate
    public var transparency: Rating
    public var dewRisk: Bool
    public var sunAltitude: Double
    public var moonAltitude: Double
    public var moonIllumination: Double
    public var planetary: Score
    public var deepSky: Score
    /// Aerosol optical depth (smoke, dust, haze) from CAMS, or nil when unavailable.
    public var aerosolOpticalDepth: Double?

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

public enum Confidence: Sendable {
    case normal, low
}

public struct NightScore: Sendable, Equatable {
    public var rating: Rating
    public var window: DateInterval?
    public var limitingFactor: LimitingFactor

    public init(rating: Rating, window: DateInterval?, limitingFactor: LimitingFactor) {
        self.rating = rating
        self.window = window
        self.limitingFactor = limitingFactor
    }
}

public struct NightForecast: Sendable, Equatable, Identifiable {
    public var id: Date { window.start }
    public var window: NightWindow
    /// The dark hours that have weather data.
    public var hours: [HourForecast]
    public var planetary: NightScore
    public var deepSky: NightScore
    public var confidence: Confidence
    public var seeingConfidence: Confidence
    public var moonIlluminationAtMidnight: Double
    /// Moon rises and sets across the whole noon-to-noon window.
    public var moon: MoonNight
    /// The global models' mean cloud spread over the dark hours, in percentage points (`ModelSpread`); nil
    /// when unknown.
    public var cloudSpread: Double?

    /// The models disagree enough on cloud that the night is low confidence.
    public var modelsDisagree: Bool { (cloudSpread ?? 0) >= ModelSpread.disagreement }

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

extension NightForecast {
    /// The selected night if it is listed and has dark hours, else tonight, or the first night with
    /// dark hours when tonight has none. `nil` when no night has dark hours.
    public static func defaultNight(selected id: NightForecast.ID?, in nights: [NightForecast]) -> NightForecast? {
        let selectable = nights.filter { !$0.hours.isEmpty }
        return selectable.first { $0.id == id } ?? selectable.first
    }
}
