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

    /// Gust speed is shown in the chosen speed unit.
    @Test func gustsUseSpeedSetting() {
        var resource = LimitingFactorText.text(
            .gusts(metersPerSecond: 12), for: .planetary, speedUnit: .knots, locale: Locale(identifier: "en_GB")
        )
        resource.locale = Locale(identifier: "en_GB")
        #expect(String(localized: resource) == "Gusts 23 kn")
    }

    @Test func coolingAndShearReadAsSeeingCauses() {
        #expect(english(.cooling, .planetary) == "Rapid cooling")
        #expect(english(.seeing, .planetary) == "Turbulent air")
    }

    /// Kept distinct from "Smoke/haze" and the "Haze (AOD)" row.
    @Test func transparencyReadsPoorTransparency() {
        #expect(english(.transparency, .deepSky) == "Poor transparency")
    }

    @Test func smokeShowsTheAOD() {
        #expect(english(.haze(opticalDepth: 1.2), .deepSky) == "Smoke/haze (AOD 1.2)")
        #expect(english(.haze(opticalDepth: 2), .planetary) == "Smoke/haze (AOD 2.0)")
        var resource = LimitingFactorText.text(
            .haze(opticalDepth: 0.6), for: .deepSky, speedUnit: .kilometersPerHour, locale: Locale(identifier: "fr_FR")
        )
        resource.locale = Locale(identifier: "en")
        #expect(String(localized: resource) == "Smoke/haze (AOD 0,6)")
    }

    @Test func noLimitingFactorDependsOnScore() {
        #expect(english(.none, .planetary) == "Clear and steady")
        #expect(english(.none, .deepSky) == "Clear and dark")
    }
}
