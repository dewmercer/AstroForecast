// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AstroForecastKit",
    platforms: [.iOS(.v17), .macOS(.v14), .watchOS(.v10)],
    products: [
        .library(name: "AstroForecastKit", targets: ["AstroForecastKit"]),
    ],
    targets: [
        .target(name: "AstroForecastKit"),
        .testTarget(
            name: "AstroForecastKitTests",
            dependencies: ["AstroForecastKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
