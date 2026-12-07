// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Letterbox",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "Letterbox", targets: ["Letterbox"]),
    ],
    targets: [
        .target(
            name: "Letterbox",
            path: "Sources/Letterbox",
            resources: [.copy("PrivacyInfo.xcprivacy")]
        ),
        .testTarget(
            name: "LetterboxTests",
            dependencies: ["Letterbox"],
            path: "Tests/LetterboxTests"
        ),
    ]
)
