// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "QTypeCore",
    platforms: [.macOS(.v13)],
    products: [.library(name: "QTypeCore", targets: ["QTypeCore"])],
    targets: [
        .target(name: "QTypeCore", path: "Sources/QTypeCore"),
        .executableTarget(name: "QTypeCoreChecks", dependencies: ["QTypeCore"], path: "Tests/QTypeCoreChecks")
    ]
)
