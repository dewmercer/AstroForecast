import Foundation
import Testing
@testable import AstroForecast

/// The link that opens the system's Location Services settings.
struct SystemSettingsLinkTests {
    #if os(macOS)
    /// The Mac has no per-app Settings page: open System Settings' Location Services pane.
    @Test func macUsesSystemSettingsPane() {
        #expect(SystemSettingsLink.locationServices.scheme == "x-apple.systempreferences")
    }
    #endif
}
