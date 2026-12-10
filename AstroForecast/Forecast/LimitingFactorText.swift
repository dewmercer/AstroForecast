import AstroForecastKit
import Foundation

/// The short, user-facing reason behind a score.
enum LimitingFactorText {
    static func text(
        _ factor: LimitingFactor,
        speedUnit: UnitSpeed = Formatters.defaultSpeedUnit(),
        locale: Locale = .current
    ) -> LocalizedStringResource {
        switch factor {
        case .cloud(let percent):
            LocalizedStringResource("Cloud \(percent)%", comment: "Limiting factor: total cloud cover percent")
        case .seeing:
            LocalizedStringResource("Turbulent air", comment: "Limiting factor: poor seeing")
        case .jetStream(let metersPerSecond):
            LocalizedStringResource(
                "Jet stream \(Formatters.speed(Double(metersPerSecond), unit: speedUnit, locale: locale))",
                comment: "Limiting factor: jet stream speed, e.g. 'Jet stream 198 km/h'"
            )
        case .transparency:
            LocalizedStringResource("Haze", comment: "Limiting factor: poor transparency")
        case .twilight:
            LocalizedStringResource("Twilight", comment: "Limiting factor: the sky never gets fully dark")
        case .moon(let illuminationPercent):
            LocalizedStringResource("Moon \(illuminationPercent)%", comment: "Limiting factor: moon up, percent illuminated")
        case .none:
            LocalizedStringResource("Clear and steady", comment: "No limiting factor: conditions are excellent")
        }
    }
}
