// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "kitten_flutter",
    platforms: [
        .iOS("16.0")
    ],
    products: [
        // The plugin name contains "_", so the library name uses "-".
        .library(name: "kitten-flutter", targets: ["kitten_flutter"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        // espeak-ng 1.52.0 (GPLv3+), static XCFramework built by
        // scripts/build_espeakng_ios.sh (device arm64, simulator arm64 + x86_64).
        // The Dart FFI layer finds its symbols with DynamicLibrary.process();
        // Sources/kitten_flutter_keepalive keeps them from being stripped.
        // SwiftPM does not allow C and Swift in one target, hence the split.
        .binaryTarget(name: "espeak-ng", path: "../Frameworks/espeak-ng.xcframework"),
        .target(
            name: "kitten_flutter_keepalive",
            dependencies: [
                "espeak-ng",
            ]
        ),
        .target(
            name: "kitten_flutter",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                "kitten_flutter_keepalive",
            ],
            resources: [
                // If the plugin requires a privacy manifest (for example, if it uses any
                // required reason APIs), update PrivacyInfo.xcprivacy and uncomment this line.
                // For more information, see:
                // https://developer.apple.com/documentation/bundleresources/privacy-manifest-files
                // .process("PrivacyInfo.xcprivacy"),
            ]
        )
    ]
)
