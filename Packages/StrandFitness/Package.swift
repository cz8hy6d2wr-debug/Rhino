// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "StrandFitness",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "StrandFitness", targets: ["StrandFitness"])],
    targets: [
        .target(name: "StrandFitness"),
    ]
)
