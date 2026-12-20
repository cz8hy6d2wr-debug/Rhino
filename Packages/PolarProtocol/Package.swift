// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "PolarProtocol",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "PolarProtocol", targets: ["PolarProtocol"]),
    ],
    targets: [
        .target(
            name: "PolarProtocol"
        ),
    ]
)
