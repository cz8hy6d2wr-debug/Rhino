// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "Biscuit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "Biscuit", targets: ["Biscuit"])],
    targets: [
        .target(name: "Biscuit", resources: [.process("Resources")]),
    ]
)
