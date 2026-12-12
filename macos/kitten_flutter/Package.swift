// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "kitten_flutter",
    platforms: [
        .macOS("14.0")
    ],
    products: [
        // The plugin name contains "_", so the library name uses "-".
        .library(name: "kitten-flutter", targets: ["kitten_flutter"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        // espeak-ng 1.52.0 (GPLv3+), built by scripts/build_espeakng_macos.sh from
        // third_party/espeak-ng: universal arm64 + x86_64, install name
        // @rpath/libespeak-ng.dylib. The Dart FFI loader finds it through the app's rpath.
        .binaryTarget(name: "espeak-ng", path: "../Libraries/libespeak-ng.xcframework"),
        .target(
            name: "kitten_flutter",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                "espeak-ng",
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
