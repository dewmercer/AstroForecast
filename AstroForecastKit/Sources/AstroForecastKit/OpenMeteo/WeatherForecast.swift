import Foundation

public enum PressureLevel: Int, CaseIterable, Sendable, Codable, CodingKeyRepresentable {
    case hPa1000 = 1000, hPa925 = 925, hPa850 = 850, hPa700 = 700
    case hPa500 = 500, hPa300 = 300, hPa250 = 250, hPa200 = 200
}

public struct LevelData: Sendable, Codable, Equatable {
    /// m/s
    public var windSpeed: Double
    /// degrees
    public var windDirection: Double
    /// °C
    public var temperature: Double
    /// %
    public var relativeHumidity: Double
    /// metres
    public var geopotentialHeight: Double

    public init(windSpeed: Double, windDirection: Double, temperature: Double,
                relativeHumidity: Double, geopotentialHeight: Double) {
        self.windSpeed = windSpeed
        self.windDirection = windDirection
        self.temperature = temperature
        self.relativeHumidity = relativeHumidity
        self.geopotentialHeight = geopotentialHeight
    }
}

public struct WeatherHour: Sendable, Codable, Equatable {
    public var time: Date
    public var temperature: Double
    public var dewPoint: Double
    public var relativeHumidity: Double
    public var windSpeed10m: Double
    public var windGusts10m: Double
    public var visibility: Double?
    public var cloudCover: Double
    public var cloudCoverLow: Double
    public var cloudCoverMid: Double
    public var cloudCoverHigh: Double
    public var levels: [PressureLevel: LevelData]

    public init(time: Date, temperature: Double, dewPoint: Double, relativeHumidity: Double,
                windSpeed10m: Double, windGusts10m: Double, visibility: Double?,
                cloudCover: Double, cloudCoverLow: Double, cloudCoverMid: Double,
                cloudCoverHigh: Double, levels: [PressureLevel: LevelData]) {
        self.time = time
        self.temperature = temperature
        self.dewPoint = dewPoint
        self.relativeHumidity = relativeHumidity
        self.windSpeed10m = windSpeed10m
        self.windGusts10m = windGusts10m
        self.visibility = visibility
        self.cloudCover = cloudCover
        self.cloudCoverLow = cloudCoverLow
        self.cloudCoverMid = cloudCoverMid
        self.cloudCoverHigh = cloudCoverHigh
        self.levels = levels
    }
}

public struct WeatherForecast: Sendable, Codable, Equatable {
    public var timeZone: TimeZone
    public var hours: [WeatherHour]

    public init(timeZone: TimeZone, hours: [WeatherHour]) {
        self.timeZone = timeZone
        self.hours = hours
    }
}
