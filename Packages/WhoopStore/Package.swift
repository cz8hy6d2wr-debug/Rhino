// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "WhoopStore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "WhoopStore", targets: ["WhoopStore"])],
    dependencies: [
        .package(path: "../WhoopProtocol"),
        .package(path: "../OuraProtocol"),
        .package(path: "../StrandTraining"),
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
    ],
    targets: [
        .target(
            name: "WhoopStore",
            dependencies: [
                "WhoopProtocol",
                "OuraProtocol",
                "StrandTraining",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
    ]
)
