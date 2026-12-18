// swift-tools-version:5.9
import PackageDescription

// The parts of SumiApp that do not draw anything: decoding files, resolving
// links and images against the open file, heading anchors and reading
// positions. Foundation only, so it is shared by every Apple platform and
// tested with `swift test`.
let package = Package(
    name: "SumiReaderKit",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "SumiReaderKit", targets: ["SumiReaderKit"]),
    ],
    targets: [
        .target(name: "SumiReaderKit"),
        .testTarget(name: "SumiReaderKitTests", dependencies: ["SumiReaderKit"]),
    ]
)
