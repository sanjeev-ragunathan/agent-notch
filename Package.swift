// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AgentNotch",
    platforms: [.macOS("15.0")],
    targets: [
        .executableTarget(
            name: "AgentNotch",
            path: "Sources/AgentNotch",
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
