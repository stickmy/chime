// swift-tools-version: 6.2
import Foundation
import PackageDescription

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let librimeInclude = "\(packageDir)/Vendor/librime/include"
let librimeLib = "\(packageDir)/Vendor/librime/lib"
let sparkleDir = "\(packageDir)/Vendor/Sparkle"

let package = Package(
    name: "RimeLiquid",
    platforms: [
        .macOS(.v26),
    ],
    products: [
        .library(name: "RimeEngine", targets: ["RimeEngine"]),
        .library(name: "LiquidUI", targets: ["LiquidUI"]),
        .executable(name: "RimeLiquidIME", targets: ["RimeLiquidIME"]),
        .executable(name: "LiquidPreview", targets: ["LiquidPreview"]),
    ],
    targets: [
        .systemLibrary(
            name: "CLibrime",
            path: "Sources/CLibrime/include"
        ),
        .target(
            name: "RimeEngine",
            dependencies: ["CLibrime"],
            cSettings: [
                .unsafeFlags(["-I\(librimeInclude)"]),
            ],
            swiftSettings: [
                .unsafeFlags(["-Xcc", "-I\(librimeInclude)"]),
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-L\(librimeLib)",
                    "-lrime",
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                    "-Xlinker", "-rpath", "-Xlinker", librimeLib,
                ]),
            ]
        ),
        .target(
            name: "LiquidUI",
            dependencies: ["RimeEngine"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuartzCore"),
            ]
        ),
        .executableTarget(
            name: "RimeLiquidIME",
            dependencies: ["RimeEngine", "LiquidUI"],
            swiftSettings: [
                .unsafeFlags(["-F\(sparkleDir)"]),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("InputMethodKit"),
                .linkedFramework("Carbon"),
                .unsafeFlags([
                    "-F\(sparkleDir)",
                    "-framework", "Sparkle",
                    "-Xlinker", "-rpath", "-Xlinker", sparkleDir,
                ]),
            ]
        ),
        .executableTarget(
            name: "LiquidPreview",
            dependencies: ["RimeEngine", "LiquidUI"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(
            name: "RimeLiquidTests",
            dependencies: ["RimeEngine", "LiquidUI"]
        ),
    ]
)
