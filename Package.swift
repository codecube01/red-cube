// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RedCube",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "RedCubeCore"),
        .executableTarget(name: "RedCube", dependencies: ["RedCubeCore"]),
        .testTarget(name: "RedCubeCoreTests", dependencies: ["RedCubeCore"]),
        .testTarget(name: "RedCubeTests", dependencies: ["RedCube", "RedCubeCore"]),
    ]
)
