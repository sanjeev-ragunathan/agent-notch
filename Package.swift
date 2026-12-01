// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "OpenNotch",
    platforms: [.macOS("15.0")],
    targets: [
        .executableTarget(
            name: "OpenNotch",
            path: "Sources/OpenNotch",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
