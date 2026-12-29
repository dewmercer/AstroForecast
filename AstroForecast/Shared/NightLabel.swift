// AstroForecast/Shared/NightLabel.swift
//
// Purpose:
//   What a night is called: "Tonight", "This Morning" from midnight, or its date; and a view modifier
//   that redraws a screen at midnight. Shared by the app, the widgets, the watch app and the complications.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// What a night is called.
enum NightLabel: Equatable, Sendable {
    /// The current night, before midnight at the place.
    case tonight
    /// The current night, from midnight at the place.
    case thisMorning
    /// Any later night: its date alone.
    case date

    /// The current night's label.
    /// - Parameters:
    ///   - window: The current (first) night.
    ///   - now: The current time.
    /// - Returns: `.thisMorning` from midnight in the place's time zone, else `.tonight`.
    static func current(_ window: NightWindow, at now: Date) -> NightLabel {
        window.isMorning(at: now) ? .thisMorning : .tonight
    }

    /// "Tonight" or "This Morning", for the screens and widgets that show only the current night.
    var heading: Text {
        switch self {
        case .thisMorning:
            Text("This Morning", comment: "Title after midnight, in place of 'Tonight': the rest of the night's observing conditions")
        case .tonight, .date:
            Text("Tonight", comment: "Widget title: tonight's observing conditions")
        }
    }
}

extension View {
    /// Sets `clock` when `window` reaches midnight, so a screen left open changes to "This Morning". After the
    /// device sleeps through midnight, it is set on waking.
    /// - Parameters:
    ///   - clock: The time the screen's labels were last brought up to date.
    ///   - window: The current night, or nil when none is shown.
    /// - Returns: The view.
    @MainActor func updatesAtMidnight(_ clock: Binding<Date>, of window: NightWindow?) -> some View {
        task(id: window) {
            guard let midnight = window?.midnight, midnight > .now else { return }
            do {
                try await Task.sleep(for: .seconds(midnight.timeIntervalSinceNow))
            } catch {
                return  // Another night, or the screen went away.
            }
            clock.wrappedValue = max(midnight, .now)
        }
    }
}
