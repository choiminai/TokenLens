// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TokenLens",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TokenLens", targets: ["TokenLens"])
    ],
    targets: [
        .executableTarget(
            name: "TokenLens",
            path: "Sources/TokenLens",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Vision")
            ]
        )
    ]
)
