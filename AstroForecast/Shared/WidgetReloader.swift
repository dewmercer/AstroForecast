// AstroForecast/Shared/WidgetReloader.swift
//
// Purpose:
//   Reloads the widgets' timelines through WidgetKit, behind a protocol tests can replace.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import WidgetKit

/// Asks the widgets to rebuild their timelines. A protocol so tests can count reloads.
@MainActor
protocol WidgetReloading {
    /// Asks every widget to rebuild its timeline.
    func reloadAll()
}

/// Reloads every widget through WidgetKit.
struct WidgetCenterReloader: WidgetReloading {
    /// Asks WidgetKit to reload every timeline.
    func reloadAll() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
