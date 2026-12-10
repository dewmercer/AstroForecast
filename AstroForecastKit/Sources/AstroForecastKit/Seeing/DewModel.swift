import Foundation

public enum DewModel {
    /// Dew is likely when the air is near saturation and there is little wind.
    public static func isRisk(_ hour: WeatherHour) -> Bool {
        hour.temperature - hour.dewPoint <= 2.5 && hour.windSpeed10m < 3
    }
}
