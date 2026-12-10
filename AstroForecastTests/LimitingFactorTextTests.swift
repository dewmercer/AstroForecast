import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

struct LimitingFactorTextTests {
    @Test func limitingFactorMoon() {
        var resource = LimitingFactorText.text(.moon(illuminationPercent: 78))
        resource.locale = Locale(identifier: "en")
        #expect(String(localized: resource) == "Moon 78%")
    }
}
