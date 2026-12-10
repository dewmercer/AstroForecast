import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// The night shown in the iPad detail column.
@MainActor
struct NightSelectionTests {
    /// The London fixture's seven nights, each given an hour so every night is selectable.
    private func nights() async throws -> [NightForecast] {
        let h = try Harness()
        h.places.add(h.london)
        await h.viewModel.load()
        guard case let .loaded(nights, _, _) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return []
        }
        let hour = try #require(nights.lazy.flatMap(\.hours).first)
        return nights.map { night in
            var night = night
            if night.hours.isEmpty { night.hours = [hour] }
            return night
        }
    }

    @Test func defaultIsTonight() async throws {
        let nights = try await nights()
        #expect(ForecastViewModel.night(selected: nil, in: nights)?.id == nights[0].id)
    }

    @Test func defaultSkipsNightsWithoutDarkHours() async throws {
        var nights = try await nights()
        nights[0].hours = []
        nights[1].hours = []
        #expect(ForecastViewModel.night(selected: nil, in: nights)?.id == nights[2].id)
    }

    @Test func noNightWithDarkHoursSelectsNothing() async throws {
        var nights = try await nights()
        for index in nights.indices { nights[index].hours = [] }
        #expect(ForecastViewModel.night(selected: nil, in: nights) == nil)
        #expect(ForecastViewModel.night(selected: nil, in: []) == nil)
    }

    @Test func keepsAValidSelection() async throws {
        let nights = try await nights()
        #expect(ForecastViewModel.night(selected: nights[3].id, in: nights)?.id == nights[3].id)
    }

    /// A selection that is no longer listed (the night has passed) or has no hours falls back to the default.
    @Test func invalidSelectionFallsBackToDefault() async throws {
        var nights = try await nights()
        #expect(ForecastViewModel.night(selected: .distantPast, in: nights)?.id == nights[0].id)
        nights[4].hours = []
        #expect(ForecastViewModel.night(selected: nights[4].id, in: nights)?.id == nights[0].id)
    }

    @Test func shownNightFollowsTheSelection() async throws {
        let h = try Harness()
        h.places.add(h.london)
        #expect(h.viewModel.shownNight == nil)  // nothing loaded yet
        await h.viewModel.load()
        guard case let .loaded(nights, _, _) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
        #expect(h.viewModel.shownNight?.id == ForecastViewModel.night(selected: nil, in: nights)?.id)
        let later = try #require(nights.last { !$0.hours.isEmpty })
        h.viewModel.selectedNightID = later.id
        #expect(h.viewModel.shownNight?.id == later.id)
    }

    @Test func selectionResetsWhenThePlaceChanges() async throws {
        let h = try Harness()
        h.places.add(h.london)
        h.places.add(h.paris)
        h.viewModel.selectedPlaceID = h.london.id
        await h.viewModel.load()
        guard case let .loaded(nights, _, _) = h.viewModel.state else {
            Issue.record("Expected loaded, got \(h.viewModel.state)")
            return
        }
        let later = try #require(nights.last { !$0.hours.isEmpty })

        // Reloading the same place keeps the selection.
        h.viewModel.selectedNightID = later.id
        await h.viewModel.load(forceRefresh: true)
        #expect(h.viewModel.selectedNightID == later.id)
        #expect(h.viewModel.shownNight?.id == later.id)

        h.viewModel.selectedPlaceID = h.paris.id
        await h.viewModel.load()
        #expect(h.viewModel.selectedNightID == nil)
    }
}

/// The hourly grid's column width: stretched to fill a wide detail column, else scrolling.
@MainActor
struct HourGridLayoutTests {
    @Test func stretchesWhenEveryHourFits() {
        #expect(NightDetailView.stretchedColumnWidth(available: 600, hourCount: 12) == 50)
        #expect(NightDetailView.stretchedColumnWidth(available: 528, hourCount: 12) == 44)
    }

    /// A short night doesn't spread a few very wide columns across the view.
    @Test func stretchIsCapped() {
        #expect(NightDetailView.stretchedColumnWidth(available: 600, hourCount: 3) == 64)
        #expect(NightDetailView.stretchedColumnWidth(available: 768, hourCount: 12) == 64)
    }

    @Test func scrollsWhenTheHoursDoNotFit() {
        #expect(NightDetailView.stretchedColumnWidth(available: 527, hourCount: 12) == nil)
        #expect(NightDetailView.stretchedColumnWidth(available: 0, hourCount: 12) == nil)
    }

    @Test func noHoursMeansNoStretch() {
        #expect(NightDetailView.stretchedColumnWidth(available: 600, hourCount: 0) == nil)
    }
}
