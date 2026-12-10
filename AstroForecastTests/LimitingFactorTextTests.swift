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

    @Test func noLimitingFactorDependsOnScore() {
        #expect(english(.none, .planetary) == "Clear and steady")
        #expect(english(.none, .deepSky) == "Clear and dark")
    }
}
