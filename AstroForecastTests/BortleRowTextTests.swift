// AstroForecastTests/BortleRowTextTests.swift
//
// Purpose:
//   Tests for the place row's Bortle label, which marks a class that was found automatically.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecast

/// Tests for `BortleText.rowLabel`.
struct BortleRowTextTests {
    /// - Parameter resource: A localized string.
    /// - Returns: Its text.
    private func text(_ resource: LocalizedStringResource) -> String { String(localized: resource) }

    /// Test: A class the user set reads as the class alone.
    @Test func handSetClassNamesTheClass() {
        #expect(text(BortleText.rowLabel(bortle: 5, isAutomatic: false)).contains("5"))
    }

    /// Test: An automatic class names the class and differs from the user's, so the user can tell them apart.
    @Test func automaticClassIsMarked() {
        let automatic = text(BortleText.rowLabel(bortle: 5, isAutomatic: true))
        #expect(automatic.contains("5"))
        #expect(automatic != text(BortleText.rowLabel(bortle: 5, isAutomatic: false)))
    }

    /// Test: The class number follows the class passed in.
    @Test func labelFollowsTheClass() {
        #expect(text(BortleText.rowLabel(bortle: 8, isAutomatic: true)).contains("8"))
    }
}
