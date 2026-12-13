// AstroForecastKit/Sources/AstroForecastKit/Widget/WidgetPlace.swift
//
// Purpose:
//   Which place a widget shows: the app's choice, the current location or a saved place, with
//   fallbacks when that place is gone.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// Which place a widget shows.
public enum WidgetPlaceChoice: Hashable, Sendable {
    /// The place selected in the app.
    case sameAsApp
    /// The device's current location.
    case currentLocation
    /// A saved place, by id.
    case saved(UUID)
}

/// Resolves a widget's place choice to a place.
public enum WidgetPlace {
    /// Resolves a widget's place choice. `nil` only when there are no places at all.
    /// - Parameters:
    ///   - choice: The widget's choice.
    ///   - current: The current-location place, or nil.
    ///   - saved: The saved places.
    ///   - appSelected: The id of the place selected in the app, or nil.
    /// - Returns: The place to show; a missing saved place falls back to the app's.
    public static func resolve(_ choice: WidgetPlaceChoice, current: Place?, saved: [Place],
                               appSelected: UUID?) -> Place? {
        switch choice {
        case .sameAsApp:
            return sameAsApp(current: current, saved: saved, appSelected: appSelected)
        case .currentLocation:
            return current ?? saved.first
        case .saved(let id):
            return saved.first { $0.id == id }
                ?? sameAsApp(current: current, saved: saved, appSelected: appSelected)
        }
    }

    /// The app's selected place, else the current location, else the first saved place.
    /// - Parameters:
    ///   - current: The current-location place, or nil.
    ///   - saved: The saved places.
    ///   - appSelected: The app's selected id, or nil.
    /// - Returns: The place, or nil when there are none.
    private static func sameAsApp(current: Place?, saved: [Place], appSelected: UUID?) -> Place? {
        if let appSelected {
            if let current, current.id == appSelected { return current }
            if let place = saved.first(where: { $0.id == appSelected }) { return place }
        }
        return current ?? saved.first
    }
}
