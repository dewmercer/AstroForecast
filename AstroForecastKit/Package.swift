// swift-tools-version: 6.0
// AstroForecastKit/Package.swift
//
// Purpose:
//   Swift Package Manager manifest for AstroForecastKit, the Foundation-only engine shared by the
//   iPhone, iPad, Mac and Apple Watch apps. It declares the library, the ParityExport developer tool
//   that writes the Windows and Android parity fixtures, and the test target with its fixture
//   resources.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import PackageDescription

/// The package: the AstroForecastKit library, the ParityExport tool and the AstroForecastKitTests suite.
let package = Package(
    name: "AstroForecastKit",
    platforms: [.iOS(.v17), .macOS(.v14), .watchOS(.v10)],
    products: [
        .library(name: "AstroForecastKit", targets: ["AstroForecastKit"]),
    ],
    targets: [
        .target(name: "AstroForecastKit"),
        // Dev tool: writes the Windows engine's parity fixtures (see windows/Parity).
        .executableTarget(name: "ParityExport", dependencies: ["AstroForecastKit"]),
        .testTarget(
            name: "AstroForecastKitTests",
            dependencies: ["AstroForecastKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
