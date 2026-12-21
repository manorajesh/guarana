// swift-tools-version: 6.0

// The app bundle is built by the Makefile. This manifest exists for `swift test` and for
// editor tooling.

import PackageDescription

let package = Package(
    name: "Guarana",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Guarana", path: "Sources/Guarana"),
        .testTarget(name: "GuaranaTests", dependencies: ["Guarana"], path: "Tests/GuaranaTests")
    ]
)
