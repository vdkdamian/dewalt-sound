// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "PiInstaller",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "PiInstaller", targets: ["PiInstaller"])],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio-ssh.git", exact: "0.15.5"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.104.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "4.5.2"),
    ],
    targets: [
        .target(name: "PiInstaller", dependencies: [
            .product(name: "NIOSSH", package: "swift-nio-ssh"),
            .product(name: "NIOCore", package: "swift-nio"),
            .product(name: "NIOPosix", package: "swift-nio"),
            .product(name: "Crypto", package: "swift-crypto"),
        ], resources: [.copy("ServerPayload")]),
        .testTarget(name: "PiInstallerTests", dependencies: [
            "PiInstaller",
            .product(name: "NIOEmbedded", package: "swift-nio"),
            .product(name: "NIOSSH", package: "swift-nio-ssh"),
        ]),
    ]
)
