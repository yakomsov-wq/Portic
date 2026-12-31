// swift-tools-version: 5.9
import PackageDescription

// Ядро без UIKit и WebKit. Собирается и тестируется и на iOS, и на Linux (swift test).
var packages: [Package.Dependency] = [
    .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.20"),
]
var libraries: [Target.Dependency] = ["ZIPFoundation"]

#if os(Linux)
// На Linux нет CryptoKit. В приложение этот пакет не попадает.
packages.append(.package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"))
libraries.append(.product(name: "Crypto", package: "swift-crypto"))
#endif

let package = Package(
    name: "PorticCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "PorticCore", targets: ["PorticCore"])],
    dependencies: packages,
    targets: [
        .target(name: "PorticCore", dependencies: libraries),
        .testTarget(name: "PorticCoreTests", dependencies: ["PorticCore", "ZIPFoundation"]),
    ]
)
