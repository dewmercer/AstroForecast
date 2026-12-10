import SwiftUI
import Testing
@testable import AstroForecast

/// Every grid cell must fill its row, or a column without dew risk ends a row short and its cells
/// sit half a row off from the columns beside it.
@MainActor
struct DewCellTests {
    @Test(arguments: [false, true])
    func fillsItsRow(dewRisk: Bool) throws {
        // Stacked as in a grid column, above a cell that always has content.
        let column = VStack(spacing: 0) {
            DewCell(dewRisk: dewRisk).frame(width: 44, height: 30)
            Color.gray.frame(width: 44, height: 30)
        }
        let image = try #require(ImageRenderer(content: column).uiImage)
        #expect(image.size == CGSize(width: 44, height: 60))
    }
}
