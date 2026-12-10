import SwiftUI
import Testing
import UIKit
@testable import AstroForecast

/// The score-name column in the score lines: wide enough for the longest name, the same for both lines.
@MainActor
struct ScoreNameColumnTests {
    private func width(_ view: some View) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 1000, height: 1000)).width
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
