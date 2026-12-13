// AstroForecast/Places/BortleAutoFill.swift
//
// Purpose:
//   Fills in an estimated Bortle class for places that have none, from light pollution data, one lookup at a time,
//   leaving the user's own choices alone.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import OSLog

/// Looks up the Bortle class of places that need one (saved places and the current location) and stores it as
/// their estimate. A class the user chose always wins: `PlaceStore` keeps it in use.
@MainActor
final class BortleAutoFill {
    /// How long a failed lookup waits before it is tried again.
    static let retryInterval: TimeInterval = 3600
    /// The Info.plist key holding the lightpollutionmap.info API key (from `LIGHT_POLLUTION_API_KEY`).
    static let apiKeyInfoKey = "AFLightPollutionAPIKey"

    /// The places.
    private let places: PlaceStore
    /// The lookup, or nil when no API key is configured.
    private let lookup: (any BortleLookup)?
    /// The current time (replaceable in tests).
    private let now: () -> Date
    /// The run in progress, if any.
    private var running: Task<Void, Never>?
    /// Set when `fillMissing()` is called during a run, so one more pass follows.
    private var requested = false
    /// When each place's failed lookup may be tried again, by place id and coordinate.
    private var retryAfter: [String: Date] = [:]

    /// Creates the auto-fill.
    /// - Parameters:
    ///   - places: The places.
    ///   - lookup: The lookup, or nil to turn auto-fill off.
    ///   - now: The current time; the system clock by default.
    init(places: PlaceStore, lookup: (any BortleLookup)?, now: @escaping () -> Date = Date.init) {
        self.places = places
        self.lookup = lookup
        self.now = now
    }

    /// The real lookup, from the API key in the app's Info.plist, or nil when the build has none.
    /// - Parameter bundle: The bundle to read the key from; the main bundle by default.
    /// - Returns: The client, or nil.
    static func configuredLookup(bundle: Bundle = .main) -> (any BortleLookup)? {
        LightPollutionClient(key: bundle.object(forInfoDictionaryKey: apiKeyInfoKey) as? String)
    }

    /// True when estimates can be looked up (the build has an API key).
    var isEnabled: Bool { lookup != nil }

    /// Looks up an estimate for every place that needs one, one at a time. Calls during a run are folded into
    /// one more pass. Returns the run, for tests to await.
    /// - Returns: The run.
    @discardableResult
    func fillMissing() -> Task<Void, Never> {
        if let running {
            requested = true
            return running
        }
        let task = Task { @MainActor in
            repeat {
                requested = false
                await fillOnce()
            } while requested
            running = nil
        }
        running = task
        return task
    }

    /// One pass over the places that need an estimate.
    private func fillOnce() async {
        guard let lookup else { return }
        for place in places.placesNeedingBortleEstimate {
            let key = "\(place.id)|\(place.coordinate.latitude),\(place.coordinate.longitude)"
            if let after = retryAfter[key], now() < after { continue }
            do {
                let estimate = try await lookup.estimatedBortle(at: place.coordinate)
                retryAfter[key] = nil
                places.setEstimatedBortle(estimate, for: place.id, at: place.coordinate)
            } catch {
                retryAfter[key] = now().addingTimeInterval(Self.retryInterval)
                Logger(subsystem: "org.davemercer.astroforecast", category: "BortleAutoFill")
                    .error("Bortle lookup failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
