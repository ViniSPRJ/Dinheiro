// swift-tools-version: 6.0
import PackageDescription

let package = Package(name: "DinheiroCore", platforms: [.macOS(.v14), .iOS(.v17)], products: [
    .library(name: "DinheiroCore", targets: ["DinheiroCore"])
], targets: [
    .target(name: "DinheiroCore", path: "Dinheiro/Core"),
    .testTarget(name: "CoreTests", dependencies: ["DinheiroCore"], path: "Tests")
])
