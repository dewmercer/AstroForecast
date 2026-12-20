// AstroForecast/Places/AutoBortle.swift
//
// Purpose:
//   Looks up places' Bortle classes on lightpollutionmap.info when the setting is on, applies them to the place
//   store, and raises one notice when a lookup fails.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Observation

/// Keeps places' automatic Bortle classes up to date.
@MainActor @Observable
final class AutoBortle {
    /// True after a lookup failed and until the user dismisses the notice. It is raised once per run of failures:
    /// not again until a lookup has succeeded.
    private(set) var failureNotice = false

    /// The places.
    @ObservationIgnored private let places: PlaceStore
    /// The settings.
    @ObservationIgnored private let settings: AppSettings
    /// Looks up a coordinate's Bortle class; throws `LightPollutionError` or a network error.
    @ObservationIgnored private let lookup: @MainActor (Coordinate) async throws -> Int
    /// The places being looked up now, so overlapping updates make one request.
    @ObservationIgnored private var inFlight: Set<UUID> = []
    /// True while a failure's notice has been raised and no lookup has succeeded since.
    @ObservationIgnored private var noticeRaised = false

    /// Creates the service.
    /// - Parameters:
    ///   - places: The places to update.
    ///   - settings: The settings, for "Set Bortle class automatically".
    ///   - lookup: Looks up a coordinate's class.
    init(places: PlaceStore, settings: AppSettings, lookup: @escaping @MainActor (Coordinate) async throws -> Int) {
        self.places = places
        self.settings = settings
        self.lookup = lookup
    }

    /// Looks a place up when it needs it. Does nothing when the setting is off, the user set the class, the place is
    /// unknown or a lookup for it is already running. A missing key or a lookup cancelled with its refresh is silent; any other failure raises the notice
    /// (once) and, for a current location that has moved 10 km or more, clears the class that no longer fits.
    /// - Parameter placeID: The saved place's or the current location's id.
    func update(placeID: UUID) async {
        guard let place = places.place(id: placeID), !inFlight.contains(placeID),
              AutoBortlePolicy.needsLookup(for: place, settingOn: settings.autoBortle) else { return }
        inFlight.insert(placeID)
        defer { inFlight.remove(placeID) }
        let point = place.coordinate
        do {
            let bortle = try await lookup(point)
            places.applyAutomaticBortle(id: placeID, bortle: bortle, pulledAt: point)
            noticeRaised = false
        } catch LightPollutionError.missingKey {
            return
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            if place.isCurrentLocation && place.bortleIsAutomatic {
                places.applyAutomaticBortle(id: placeID, bortle: nil, pulledAt: point)
            }
            if !noticeRaised {
                noticeRaised = true
                failureNotice = true
            }
        }
    }

    /// Looks up every place that needs it: the current location and the saved places.
    func updateAll() async {
        let ids = (places.current.map { [$0.id] } ?? []) + places.saved.map(\.id)
        for id in ids { await update(placeID: id) }
    }

    /// Hides the failure notice. It stays hidden until a lookup has succeeded and then failed again.
    func dismissNotice() {
        failureNotice = false
    }
}
