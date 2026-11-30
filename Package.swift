// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KeyPadUltra",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "KeyPadCore", targets: ["KeyPadCore"]),
        .executable(name: "KeyPadUltra", targets: ["KeyPadUltra"]),
        .executable(name: "KeyPadCoreVerifier", targets: ["KeyPadCoreVerifier"])
    ],
    targets: [
        .target(
            name: "KeyPadCore",
            path: "Sources/KeyPadCore"
        ),
        .executableTarget(
            name: "KeyPadUltra",
            dependencies: ["KeyPadCore"],
            path: "Sources/KeyPadUltra",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("IOBluetoothUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "KeyPadCoreVerifier",
            dependencies: ["KeyPadCore"],
            path: "Sources/KeyPadCoreVerifier"
        )
    ]
)
