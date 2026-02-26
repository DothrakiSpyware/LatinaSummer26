// swift-tools-version: 5.9
// NOTE: This Package.swift is for reference / Swift Package Index visibility only.
// The actual build is done via the Xcode project (.xcodeproj).
// The app has zero external Swift Package dependencies — all services use URLSession
// and Apple's built-in frameworks only.

import PackageDescription

let package = Package(
    name: "LatinaSummer26",
    platforms: [.iOS(.v17)],
    targets: [
        .target(
            name: "LatinaSummer26",
            path: "LatinaSummer26",
            exclude: ["Info.plist"],
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency")
            ]
        )
    ]
)
