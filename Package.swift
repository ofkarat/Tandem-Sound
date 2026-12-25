// swift-tools-version:5.9
// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import PackageDescription

// For editing in Xcode or another editor. The app itself is built by Scripts/build.sh, which works
// with the Command Line Tools alone.
let package = Package(
    name: "TandemSound",
    platforms: [.macOS("14.2")],
    products: [
        .executable(name: "TandemSound", targets: ["TandemSound"]),
    ],
    targets: [
        .target(
            name: "TandemDSP",
            path: "Sources/TandemDSP",
            linkerSettings: [.linkedFramework("Accelerate"), .linkedFramework("CoreAudio")]
        ),
        .executableTarget(
            name: "TandemSound",
            dependencies: ["TandemDSP"],
            path: "Sources/TandemSound"
        ),
    ]
)
