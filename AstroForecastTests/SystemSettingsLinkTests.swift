import Foundation
import Testing
@testable import AstroForecast

/// The link that opens the system's Location Services settings.
struct SystemSettingsLinkTests {
    #if os(macOS)
    /// The Mac has no per-app Settings page: open System Settings' Location Services pane.
    @Test func macUsesSystemSettingsPane() {
        #expect(
            SystemSettingsLink.locationServices.absoluteString
                == "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices"
        )
    }
    #endif
}
