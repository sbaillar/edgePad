// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "EdgePad",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "EdgePad",
            path: "Sources/EdgePad",
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("ServiceManagement")]
        )
    ]
)
