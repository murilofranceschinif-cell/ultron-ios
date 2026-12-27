// swift-tools-version: 6.0
import PackageDescription

// O cérebro do ULTRON: Swift puro, sem UIKit. Compila e é testado também em Linux.
let package = Package(
    name: "UltronCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "UltronCore", targets: ["UltronCore"])],
    targets: [
        .target(name: "UltronCore"),
        .testTarget(name: "UltronCoreTests", dependencies: ["UltronCore"]),
    ]
)
