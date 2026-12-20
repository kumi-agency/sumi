// swift-tools-version:5.9
import PackageDescription

// The Rust core ships as a static XCFramework with the C header
// crates/sumi-ffi/include/sumi_ffi.h, in the C module SumiFFIC.
//
// Releases set `releaseURL` and `releaseChecksum` to the archive attached to
// the GitHub release, so that apps only need this package's URL. Until then,
// or when `SUMI_LOCAL_FFI` is set, the package uses a local build from
// `scripts/build-xcframework.sh`.
let releaseURL: String? = nil
let releaseChecksum = ""

let ffiBinary: Target = {
    if let url = releaseURL, Context.environment["SUMI_LOCAL_FFI"] == nil {
        return .binaryTarget(name: "SumiFFIC", url: url, checksum: releaseChecksum)
    }
    return .binaryTarget(name: "SumiFFIC", path: "build/apple/SumiFFIC.xcframework")
}()

let package = Package(
    name: "Sumi",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "SumiCore", targets: ["SumiCore"]),
        .library(name: "SumiUIKit", targets: ["SumiUIKit"]),
        .library(name: "SumiAppKit", targets: ["SumiAppKit"]),
        .library(name: "SumiSwiftUI", targets: ["SumiSwiftUI"]),
    ],
    targets: [
        ffiBinary,
        // Hand-written Swift API over the C functions of SumiFFIC.
        .target(name: "SumiFFI", dependencies: ["SumiFFIC"], path: "apple/Sources/SumiFFI"),
        // Shared by UIKit and AppKit: theme, attributed strings, render items
        // and streaming.
        .target(
            name: "SumiCore",
            dependencies: ["SumiFFI"],
            path: "apple/Sources/SumiCore",
            // The KaTeX fonts that formulas are drawn with.
            resources: [.copy("Resources/KaTeX")]
        ),
        .target(name: "SumiUIKit", dependencies: ["SumiCore"], path: "apple/Sources/SumiUIKit"),
        .target(name: "SumiAppKit", dependencies: ["SumiCore"], path: "apple/Sources/SumiAppKit"),
        .target(
            name: "SumiSwiftUI",
            dependencies: [
                "SumiCore",
                .target(name: "SumiUIKit", condition: .when(platforms: [.iOS])),
                .target(name: "SumiAppKit", condition: .when(platforms: [.macOS])),
            ],
            path: "apple/Sources/SumiSwiftUI"
        ),
        .testTarget(name: "SumiFFITests", dependencies: ["SumiFFI"], path: "apple/Tests/SumiFFITests"),
        .testTarget(name: "SumiCoreTests", dependencies: ["SumiCore"], path: "apple/Tests/SumiCoreTests"),
        .testTarget(name: "SumiAppKitTests", dependencies: ["SumiAppKit"], path: "apple/Tests/SumiAppKitTests"),
        // Runs on the iOS simulator (see CI); empty on macOS.
        .testTarget(name: "SumiUIKitTests", dependencies: ["SumiUIKit"], path: "apple/Tests/SumiUIKitTests"),
    ]
)
