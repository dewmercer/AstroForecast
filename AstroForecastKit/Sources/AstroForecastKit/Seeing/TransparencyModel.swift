import Foundation

/// v1 heuristic sky-transparency model: humidity, high cloud, aerosols and visibility.
public enum TransparencyModel {
    private static let humidityLevels: [PressureLevel] = [.hPa850, .hPa700, .hPa500]

    public static func rating(_ hour: WeatherHour, aerosolOpticalDepth: Double?) -> Rating {
        var penalty = 0.0
        let humidities = humidityLevels.compactMap { hour.levels[$0]?.relativeHumidity }
        if !humidities.isEmpty {
            let meanRH = humidities.reduce(0, +) / Double(humidities.count)
            penalty += clamp((meanRH - 40) / 25, 0, 2)
        }
        penalty += clamp(hour.cloudCoverHigh / 40, 0, 1.5)
        if let aod = aerosolOpticalDepth { penalty += clamp((aod - 0.1) / 0.15, 0, 1.5) }
        if (hour.visibility ?? .infinity) < 10_000 { penalty += 0.5 }
        return Rating(clamping: 5 - penalty)
    }

    private static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, x))
    }
}
