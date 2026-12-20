// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "ScaleProtocol",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "ScaleProtocol", targets: ["ScaleProtocol"]),
    ],
    targets: [
        .target(
            name: "ScaleProtocol"
        ),
    ]
)
