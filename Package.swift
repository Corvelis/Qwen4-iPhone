// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

let package = Package(
    name: "PocketQwen",
    platforms: [.iOS(.v18)],
    products: [.library(name: "PocketQwen", targets: ["PocketQwen"])],
    targets: [
        .binaryTarget(
            name: "PocketQwenNative",
            path: "Frameworks/PocketQwenNative.xcframework"
        ),
        .target(name: "PocketQwen", dependencies: ["PocketQwenNative"]),
        .testTarget(name: "PocketQwenTests", dependencies: ["PocketQwen"]),
    ]
)
