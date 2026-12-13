// AstroForecast/Shared/PlacesSnapshot.swift
//
// Purpose:
//   The places file (places.json) shared by the app and the widgets: the saved places and the current
//   location.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation

/// The saved places and the current location as stored in `places.json`. `PlaceStore` reads and writes
/// it; the widgets only read it.
struct PlacesSnapshot: Codable, Equatable, Sendable {
    /// The saved places, in the user's order.
    var saved: [Place]
    /// The current-location place, or nil.
    var current: Place?

    /// The file's places, or nil when it is missing or unreadable (including out-of-range coordinates).
    /// - Parameter url: The file's location.
    /// - Returns: The snapshot, or nil.
    static func read(from url: URL) -> PlacesSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PlacesSnapshot.self, from: data)
    }
}
