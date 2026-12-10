import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// The widget's entry builder: which content a widget shows for a place choice, settings and fetch.
struct TonightProviderTests {
    private let london = Place(name: "London", coordinate: Coordinate(latitude: 51.51, longitude: -0.13)!)

    private func migratedSettings(_ storage: TestStorage, ignoreMoon: Bool = false) -> SharedSettingsReader {
        storage.defaults.set(true, forKey: SharedStorageMigration.flagKey)
        storage.defaults.set(ignoreMoon, forKey: SettingsKey.ignoreMoonForDeepSky)
        return SharedSettingsReader(defaults: storage.defaults)
    }

    private func content(
        places: (current: Place?, saved: [Place]), settings: SharedSettingsReader,
        bundle: ForecastBundle? = nil, servedFromCacheAfterError: Bool = false
    ) async -> TonightEntryContent {
        await TonightEntryContent.makeContent(
            choice: .sameAsApp, places: places, settings: settings,
            fetch: { _ in
                guard let bundle else { throw URLError(.notConnectedToInternet) }
                return (bundle, servedFromCacheAfterError: servedFromCacheAfterError)
            },
            now: MoonlitLondon.afternoon
        )
    }

    @Test func contentSetUpWhenNotMigrated() async {
        let storage = TestStorage()
        let result = await content(places: (nil, []), settings: SharedSettingsReader(defaults: storage.defaults))
        #expect(result == .setUp)
    }

    @Test func contentChooseAPlaceWhenNoPlaces() async {
        let storage = TestStorage()
        let result = await content(places: (nil, []), settings: migratedSettings(storage))
        #expect(result == .chooseAPlace)
    }

    @Test func contentUsesIgnoreMoon() async throws {
        let bundle = MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon)
        let moonlit = await content(places: (nil, [london]), settings: migratedSettings(TestStorage()), bundle: bundle)
        let dark = await content(
            places: (nil, [london]), settings: migratedSettings(TestStorage(), ignoreMoon: true), bundle: bundle
        )
        guard case let .summary(moonlitSummary) = moonlit, case let .summary(darkSummary) = dark else {
            Issue.record("Expected summaries, got \(moonlit) and \(dark)")
            return
        }
        #expect(moonlitSummary.placeID == london.id)
        #expect(darkSummary.night.deepSky.rating > moonlitSummary.night.deepSky.rating)
    }

    @Test func contentStaleAfterFailedFetch() async {
        let bundle = MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon.addingTimeInterval(-7 * 3600))
        let result = await content(
            places: (nil, [london]), settings: migratedSettings(TestStorage()), bundle: bundle,
            servedFromCacheAfterError: true
        )
        guard case let .summary(summary) = result else {
            Issue.record("Expected a summary, got \(result)")
            return
        }
        #expect(summary.isStale)
    }
}
