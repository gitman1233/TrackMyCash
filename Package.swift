// swift-tools-version:5.9
// Этот пакет нужен только для быстрых тестов логики расчётов (`swift test` в CI).
// Само приложение собирается из project.yml через XcodeGen.
import PackageDescription

let package = Package(
    name: "TrackMyCashCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "TrackMyCashCore", path: "App/Domain"),
        .testTarget(
            name: "TrackMyCashCoreTests",
            dependencies: ["TrackMyCashCore"],
            path: "Tests/CoreTests"
        ),
    ]
)
