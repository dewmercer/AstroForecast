import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

struct LimitingFactorTextTests {
    private func english(_ factor: LimitingFactor, _ kind: NightScoreKind) -> String {
        var resource = LimitingFactorText.text(factor, for: kind, speedUnit: .kilometersPerHour)
        resource.locale = Locale(identifier: "en")
        return String(localized: resource)
    }

    @Test func limitingFactorMoon() {
        #expect(english(.moon(illuminationPercent: 78), .deepSky) == "Moon 78%")
    }

    /// Jet-stream speed is shown in the chosen speed unit.
    @Test func jetStreamUsesSpeedSetting() {
        var resource = LimitingFactorText.text(
            .jetStream(metersPerSecond: 50), for: .planetary, speedUnit: .knots, locale: Locale(identifier: "en_GB")
        )
        resource.locale = Locale(identifier: "en_GB")
        #expect(String(localized: resource) == "Jet stream 97 kn")
    }

    @Test func noLimitingFactorDependsOnScore() {
        #expect(english(.none, .planetary) == "Clear and steady")
        #expect(english(.none, .deepSky) == "Clear and dark")
    }
}
