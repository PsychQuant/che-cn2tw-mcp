// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CheCn2TwMCP",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "CheCn2TwMCPCore", targets: ["CheCn2TwMCPCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "0.10.2")
    ],
    targets: [
        .target(
            name: "CheCn2TwMCPCore",
            dependencies: [.product(name: "MCP", package: "swift-sdk")],
            path: "Sources/CheCn2TwMCPCore"
        ),
        .executableTarget(
            name: "CheCn2TwMCP",
            dependencies: ["CheCn2TwMCPCore"],
            path: "Sources/CheCn2TwMCP"
        ),
        .testTarget(
            name: "CheCn2TwMCPTests",
            dependencies: ["CheCn2TwMCPCore"],
            path: "Tests/CheCn2TwMCPTests"
        )
    ]
)
