// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenRoom",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "OpenRoomDSP",
            targets: ["OpenRoomDSP"]
        ),
        .executable(
            name: "OpenRoom",
            targets: ["OpenRoomApp"]
        )
    ],
    targets: [
        .target(
            name: "OpenRoomDSP",
            path: "Sources/OpenRoomDSP",
            publicHeadersPath: "include",
            cxxSettings: [
                .unsafeFlags(["-std=c++20", "-O3", "-fno-exceptions", "-Wall", "-Wextra"])
            ],
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("Accelerate")
            ]
        ),
        .executableTarget(
            name: "OpenRoomApp",
            dependencies: ["OpenRoomDSP"],
            path: "Sources/OpenRoomApp",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Metal"),
                .linkedFramework("QuartzCore")
            ]
        ),
        .executableTarget(
            name: "OpenRoomDSPTests",
            dependencies: ["OpenRoomDSP"],
            path: "Tests/OpenRoomDSPTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ],
    cxxLanguageStandard: .cxx20
)
