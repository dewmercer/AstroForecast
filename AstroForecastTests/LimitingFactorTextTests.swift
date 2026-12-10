import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

struct LimitingFactorTextTests {
    private func english(_ factor: LimitingFactor, _ kind: NightScoreKind) -> String {
        var resource = LimitingFactorText.text(factor, for: kind)
        resource.locale = Locale(identifier: "en")
        return String(localized: resource)
    }

    @Test func limitingFactorMoon() {
        #expect(english(.moon(illuminationPercent: 78), .deepSky) == "Moon 78%")
    }

    /// Jet-stream speed is always km/h, even where the locale's speed unit is mph.
    @Test func jetStreamAlwaysInKilometersPerHour() {
        var resource = LimitingFactorText.text(
            .jetStream(metersPerSecond: 50), for: .planetary, locale: Locale(identifier: "en_US")
        )
        resource.locale = Locale(identifier: "en_US")
        #expect(String(localized: resource) == "Jet stream 180 km/h")
    }

    @Test func noLimitingFactorDependsOnScore() {
        #expect(english(.none, .planetary) == "Clear and steady")
        #expect(english(.none, .deepSky) == "Clear and dark")
    }
}
