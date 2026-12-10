import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

@MainActor
struct AppSettingsTests {
    private let suiteName = "AppSettingsTests-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }

    private func makeSettings(locale: Locale = Locale(identifier: "en_GB")) -> AppSettings {
        AppSettings(defaults: defaults, locale: locale)
    }

    @Test func ruleDefaultsOff() {
        #expect(makeSettings().notificationRule.enabled == false)
    }

    @Test func rulePersists() {
        let placeID = UUID()
        let settings = makeSettings()
        settings.notificationRule = NotificationRule(
            enabled: true, placeID: placeID, scoreKind: .deepSky, threshold: .excellent, hour: 17, minute: 30
        )
        let reloaded = makeSettings()
        #expect(reloaded.notificationRule == NotificationRule(
            enabled: true, placeID: placeID, scoreKind: .deepSky, threshold: .excellent, hour: 17, minute: 30
        ))
    }

    @Test func displayChoicesPersist() {
        let settings = makeSettings()
        settings.temperatureUnit = .fahrenheit
        settings.speedUnit = .knots
        settings.coordinateFormat = .degreesMinutesSeconds
        settings.timeDisplay = .utc
        let reloaded = makeSettings()
        #expect(reloaded.temperatureUnit == .fahrenheit)
        #expect(reloaded.speedUnit == .knots)
        #expect(reloaded.coordinateFormat == .degreesMinutesSeconds)
        #expect(reloaded.timeDisplay == .utc)
    }

    @Test func sentNightKeysKeepTheLatestFourteen() {
        let settings = makeSettings()
        for day in 1...20 { settings.recordSent("key-\(day)") }
        let reloaded = makeSettings()
        #expect(reloaded.sentNightKeys == Set((7...20).map { "key-\($0)" }))
    }

    @Test(arguments: [
        ("en_US", UnitTemperature.fahrenheit, UnitSpeed.milesPerHour),
        ("en_GB", UnitTemperature.celsius, UnitSpeed.milesPerHour),
        ("fr_FR", UnitTemperature.celsius, UnitSpeed.kilometersPerHour),
    ])
    func automaticUnitsFollowRegion(identifier: String, temperature: UnitTemperature, speed: UnitSpeed) {
        let settings = makeSettings(locale: Locale(identifier: identifier))
        #expect(settings.temperatureUnit == nil)
        #expect(settings.speedUnit == nil)
        #expect(settings.resolvedTemperatureUnit == temperature)
        #expect(settings.resolvedSpeedUnit == speed)
    }

    @Test func chosenUnitOverridesRegion() {
        let settings = makeSettings(locale: Locale(identifier: "en_US"))
        settings.speedUnit = .metersPerSecond
        settings.temperatureUnit = .celsius
        #expect(settings.resolvedSpeedUnit == .metersPerSecond)
        #expect(settings.resolvedTemperatureUnit == .celsius)
    }

    /// Local shows the place's zone; UTC renders a Tokyo 21:00-local hour as "12:00".
    @Test func utcDisplayRendersTimesInUTC() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 21)))
        let gb = Locale(identifier: "en_GB")

        let settings = makeSettings()
        #expect(Formatters.time(date, in: settings.displayTimeZone(for: tokyo), locale: gb) == "21:00")
        settings.timeDisplay = .utc
        #expect(Formatters.time(date, in: settings.displayTimeZone(for: tokyo), locale: gb) == "12:00")
    }

    @Test func enablingWithPermissionTurnsRuleOn() async {
        let settings = makeSettings()
        let granted = await settings.enableNotifications(center: FakeNotificationCenter(grants: true))
        #expect(granted)
        #expect(settings.notificationRule.enabled)
    }

    @Test func deniedPermissionLeavesRuleOff() async {
        let settings = makeSettings()
        let granted = await settings.enableNotifications(center: FakeNotificationCenter(grants: false))
        #expect(!granted)
        #expect(settings.notificationRule.enabled == false)
    }
}
