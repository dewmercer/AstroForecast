import SwiftUI
import Testing
@testable import AstroForecast

/// The night grid's smoke and haze row.
@MainActor
struct HazeRowTests {
    @Test func gridHasAHazeRowAfterTransparency() throws {
        let rows = NightDetailView.rows(speedUnit: .kilometersPerHour, temperatureUnit: .celsius)
        let index = try #require(rows.firstIndex { $0.kind == .haze })
        #expect(rows[index].title == "Haze (AOD)")
        #expect(rows[index - 1].kind == .transparency)
        // Titles are the row ids, so they must stay unique.
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    @Test func showsAODToOneDecimal() {
        #expect(HazeCell.text(nil) == nil)
        #expect(HazeCell.text(0.04, locale: Locale(identifier: "en")) == "0.0")
        #expect(HazeCell.text(1.234, locale: Locale(identifier: "en")) == "1.2")
        #expect(HazeCell.text(0.6, locale: Locale(identifier: "fr_FR")) == "0,6")
    }

    @Test func shadedFromTheDeepSkyCap() {
        #expect(HazeCell.shade(nil) == 0)
        #expect(HazeCell.shade(0.44) == 0)
        #expect(HazeCell.shade(0.5) > 0)
        #expect(HazeCell.shade(1.0) > HazeCell.shade(0.5))
    }

    /// Shading follows the displayed value, so a cell reading "0.5" or "1.0" is shaded to match.
    @Test func shadeAgreesWithTheLabel() {
        #expect(HazeCell.text(0.46, locale: Locale(identifier: "en")) == "0.5")
        #expect(HazeCell.shade(0.46) == HazeCell.shade(0.5))
        #expect(HazeCell.text(0.44, locale: Locale(identifier: "en")) == "0.4")
        #expect(HazeCell.shade(0.44) == 0)
        #expect(HazeCell.text(0.96, locale: Locale(identifier: "en")) == "1.0")
        #expect(HazeCell.shade(0.96) == HazeCell.shade(1.0))
    }

    /// Every grid cell must fill its row, or the columns drift out of line (see `DewCellTests`).
    @Test(arguments: [nil, 0.2, 1.5] as [Double?])
    func fillsItsRow(aod: Double?) throws {
        let column = VStack(spacing: 0) {
            HazeCell(aerosolOpticalDepth: aod).frame(width: 44, height: 30)
            Color.gray.frame(width: 44, height: 30)
        }
        // A CGImage, as UIImage is iOS only; the renderer's scale is 1, so pixels are points.
        let image = try #require(ImageRenderer(content: column).cgImage)
        #expect(CGSize(width: image.width, height: image.height) == CGSize(width: 44, height: 60))
    }
}
