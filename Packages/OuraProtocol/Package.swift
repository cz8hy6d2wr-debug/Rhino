// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "OuraProtocol",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "OuraProtocol", targets: ["OuraProtocol"]),
        .executable(name: "oura-decode", targets: ["oura-decode"]),
    ],
    targets: [
        .target(
            name: "OuraProtocol"
        ),
        .executableTarget(
            name: "oura-decode",
            dependencies: ["OuraProtocol"]
        ),
    ]
)
