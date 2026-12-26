// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CheCn2TwMCP",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "CheCn2TwMCPCore", targets: ["CheCn2TwMCPCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "1.0.0"),
        .package(url: "https://github.com/PsychQuant/che-mcp-kit-swift.git", .upToNextMinor(from: "0.3.0"))
    ],
    targets: [
        .target(
            name: "CheCn2TwMCPCore",
            dependencies: [
                .product(name: "MCP", package: "swift-sdk"),
                // It is for macOS only.
                .product(name: "CheMCPKit", package: "che-mcp-kit-swift", condition: .when(platforms: [.macOS]))
            ],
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
