// AstroForecastTests/DewCellTests.swift
//
// Purpose:
//   Tests that the night grid's dew cell fills its row in every hour.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import SwiftUI
import Testing
@testable import AstroForecast

/// Every grid cell must fill its row, or a column without dew risk ends a row short and its cells
/// sit half a row off from the columns beside it.
@MainActor
struct DewCellTests {
    /// Test: Fills its row.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    /// - Parameter dewRisk: Whether the hour has dew risk.
    @Test(arguments: [false, true])
    func fillsItsRow(dewRisk: Bool) throws {
        // Stacked as in a grid column, above a cell that always has content.
        let column = VStack(spacing: 0) {
            DewCell(dewRisk: dewRisk).frame(width: 44, height: 30)
            Color.gray.frame(width: 44, height: 30)
        }
        // A CGImage, as UIImage is iOS only; the renderer's scale is 1, so pixels are points.
        let image = try #require(ImageRenderer(content: column).cgImage)
        #expect(CGSize(width: image.width, height: image.height) == CGSize(width: 44, height: 60))
    }
}
