// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "WABridge",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "WABridge",
            path: "Sources/WABridge",
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("Network"), .linkedFramework("ServiceManagement")]
        ),
    ]
)
