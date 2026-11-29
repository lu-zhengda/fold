// swift-tools-version:6.2
import PackageDescription
let package = Package(
    name: "FoldMock",
    platforms: [.macOS("26.0")],
    targets: [.executableTarget(name: "FoldMock", path: "Sources/FoldMock",
        swiftSettings: [.swiftLanguageMode(.v5)])]
)
