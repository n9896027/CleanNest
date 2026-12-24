// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CleanNest",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "CleanNest", targets: ["CleanNest"]),
        .executable(name: "CleanNestLoginItem", targets: ["CleanNestLoginItem"]),
        .executable(name: "CleanNestSelfTest", targets: ["CleanNestSelfTest"]),
        .executable(name: "CleanNestRuleBundleTool", targets: ["CleanNestRuleBundleTool"]),
        .executable(name: "CleanNestMCP", targets: ["CleanNestMCP"]),
        .executable(name: "CleanNestCLI", targets: ["CleanNestCLI"]),
        .executable(name: "CleanNestScanner", targets: ["CleanNestScanner"]),
        .executable(name: "CleanNestWidgets", targets: ["CleanNestWidgets"]),
        .executable(name: "CleanNestThermalHelper", targets: ["CleanNestThermalHelper"])
    ],
    targets: [
        .target(
            name: "CleanNestCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("IOKit"),
                .linkedFramework("SystemConfiguration")
            ]
        ),
        .target(
            name: "CleanNestThermalContract",
            linkerSettings: [
                .linkedFramework("Security")
            ]
        ),
        .target(
            name: "CleanNestMutation",
            dependencies: ["CleanNestCore", "CleanNestThermalContract"],
            linkerSettings: [
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "CleanNest",
            dependencies: ["CleanNestCore", "CleanNestMutation", "CleanNestThermalContract"],
            exclude: ["Shaders/CNShaders.metal"],
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("Quartz"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Security")
            ]
        ),
        .executableTarget(
            name: "CleanNestSelfTest",
            dependencies: ["CleanNestCore"]
        ),
        .executableTarget(
            name: "CleanNestRuleBundleTool",
            dependencies: ["CleanNestCore"]
        ),
        .executableTarget(
            name: "CleanNestLoginItem",
            linkerSettings: [
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "CleanNestMCP",
            dependencies: ["CleanNestCore"]
        ),
        .executableTarget(
            name: "CleanNestCLI",
            dependencies: ["CleanNestCore"]
        ),
        .executableTarget(
            name: "CleanNestScanner",
            dependencies: ["CleanNestCore"]
        ),
        .executableTarget(
            name: "CleanNestThermalHelper",
            dependencies: ["CleanNestThermalContract"],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Security"),
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/CleanNestThermalHelper-Info.plist"
                ])
            ]
        ),
        .executableTarget(
            name: "CleanNestWidgets",
            dependencies: ["CleanNestCore"],
            linkerSettings: [
                .linkedFramework("WidgetKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "CleanNestCoreTests",
            dependencies: ["CleanNest", "CleanNestCore", "CleanNestMutation", "CleanNestThermalContract"]
        )
    ]
)
