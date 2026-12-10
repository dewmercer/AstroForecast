import Foundation
import Testing
@testable import AstroForecastKit

struct LunarTests {
    /// Converts a Julian Day back to a `Date` (treating TD as UT).
    private func date(julianDay: Double) -> Date {
        Date(timeIntervalSince1970: (julianDay - 2440587.5) * 86400)
    }

    @Test func moonMeeus47a() {
        let position = Lunar.equatorial(julianDay: 2448724.5)
        #expect(abs(position.rightAscension - 134.688470) < 0.05)
        #expect(abs(position.declination - 13.768368) < 0.05)
    }

    @Test func moonIlluminationMeeus48a() {
        let illumination = Lunar.illumination(at: date(julianDay: 2448724.5))
        #expect(abs(illumination - 0.6786) < 0.005)
    }
}
