// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WearBar",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(name: "WearBar", targets: ["WearBar"])
    ],
    targets: [
        .executableTarget(
            name: "WearBar",
            path: "Sources/WearBar",
            linkerSettings: [
                .linkedFramework("Security"),
                .linkedFramework("WebKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("LocalAuthentication"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "WearBarTests",
            dependencies: ["WearBar"],
            path: "Tests/WearBarTests"
        )
    ]
)
