// AstroForecast/App/SystemSettingsLink.swift
//
// Purpose:
//   The system settings link for turning location access back on, per platform.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
#if os(iOS)
import UIKit
#endif

/// Where to send the user to turn location access back on.
enum SystemSettingsLink {
    /// iOS: the app's own page in Settings. macOS: System Settings' Location Services pane.
    static var locationServices: URL {
        #if os(iOS)
        URL(string: UIApplication.openSettingsURLString)!
        #else
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!
        #endif
    }
}
