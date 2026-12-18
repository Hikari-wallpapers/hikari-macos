// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Hikari",
    defaultLocalization: "ru",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Hikari", targets: ["Hikari"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0")
    ],
    targets: [
        .target(
            name: "HikariCore",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/HikariCore",
            resources: [
                .copy("Resources/Starlight.mp4"),
                .copy("Resources/AppIcon.icns"),
                .process("Resources/Localizable.xcstrings")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("WebKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AppIntents"),
                .linkedFramework("ScreenCaptureKit")
            ]
        ),
        .executableTarget(
            name: "Hikari",
            dependencies: ["HikariCore"],
            path: "Sources/Hikari",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "HikariTests",
            dependencies: ["HikariCore"],
            path: "Tests/HikariTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
