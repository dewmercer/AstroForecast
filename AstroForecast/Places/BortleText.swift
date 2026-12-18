// AstroForecast/Places/BortleText.swift
//
// Purpose:
//   The light-pollution menu's labels for the Bortle classes.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// The Bortle scale's classes, as the light pollution menu names them.
enum BortleText {
    /// - Parameter bortle: The Bortle class, 1–9 (anything above 9 reads as 9).
    /// - Returns: The class's label, e.g. "3 · Rural sky".
    static func label(_ bortle: Int) -> LocalizedStringResource {
        switch bortle {
        case 1: LocalizedStringResource("1 · Excellent dark site", comment: "Bortle class 1")
        case 2: LocalizedStringResource("2 · Typical dark site", comment: "Bortle class 2")
        case 3: LocalizedStringResource("3 · Rural sky", comment: "Bortle class 3")
        case 4: LocalizedStringResource("4 · Rural/suburban transition", comment: "Bortle class 4")
        case 5: LocalizedStringResource("5 · Suburban sky", comment: "Bortle class 5")
        case 6: LocalizedStringResource("6 · Bright suburban sky", comment: "Bortle class 6")
        case 7: LocalizedStringResource("7 · Suburban/urban transition", comment: "Bortle class 7")
        case 8: LocalizedStringResource("8 · City sky", comment: "Bortle class 8")
        default: LocalizedStringResource("9 · Inner-city sky", comment: "Bortle class 9")
        }
    }

    /// - Parameters:
    ///   - bortle: The Bortle class, 1–9.
    ///   - isAutomatic: True when the class was found automatically rather than set by the user.
    /// - Returns: The label for the place's row, e.g. "Bortle 5" or "Bortle 5 (automatic)".
    static func rowLabel(bortle: Int, isAutomatic: Bool) -> LocalizedStringResource {
        isAutomatic
            ? LocalizedStringResource("Bortle \(bortle) (automatic)", comment: "A place's light pollution class found automatically, e.g. 'Bortle 5 (automatic)'")
            : LocalizedStringResource("Bortle \(bortle)", comment: "A place's light pollution class, e.g. 'Bortle 5'")
    }
}
