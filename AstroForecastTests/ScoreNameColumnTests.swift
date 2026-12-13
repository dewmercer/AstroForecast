// AstroForecastTests/ScoreNameColumnTests.swift
//
// Purpose:
//   Tests that the score-name column fits the longest score name on both score lines.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import SwiftUI
import Testing
@testable import AstroForecast
#if os(iOS)
import UIKit
/// The platform's hosting controller.
private typealias HostingController = UIHostingController
#else
import AppKit
/// The platform's hosting controller.
private typealias HostingController = NSHostingController
#endif

/// The score-name column in the score lines: wide enough for the longest name, the same for both lines.
@MainActor
struct ScoreNameColumnTests {
    /// - Parameter view: The view.
    /// - Returns: Its natural width.
    private func width(_ view: some View) -> CGFloat {
        HostingController(rootView: view).sizeThatFits(in: CGSize(width: 1000, height: 1000)).width
    }

    /// Spanish "Cielo profundo" was cut to "Cielo profu…" in an 84 pt column.
    @Test func fitsTheLongestNameOnBothLines() {
        let names = [Text(verbatim: "Planetas"), Text(verbatim: "Cielo profundo")]
        let natural = width(Text(verbatim: "Cielo profundo").fixedSize())
        let short = width(ScoreNameColumn(name: names[0], allNames: names))
        let long = width(ScoreNameColumn(name: names[1], allNames: names))
        #expect(long >= natural)
        #expect(short == long)
    }

    /// Short names keep the original column, so English doesn't change.
    @Test func keepsTheMinimumWidthForShortNames() {
        let names = [Text(verbatim: "Planetary"), Text(verbatim: "Deep sky")]
        #expect(width(ScoreNameColumn(name: names[0], allNames: names)) == 84)
    }
}
