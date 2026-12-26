// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MacPower",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MacPower", targets: ["MacPower"])
    ],
    targets: [
        .target(
            name: "CSMC",
            path: "Sources/CSMC",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation")
            ]
        ),
        .executableTarget(
            name: "MacPower",
            dependencies: ["CSMC"],
            path: "Sources/MacPower",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Charts"),
                .linkedFramework("IOKit"),
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
