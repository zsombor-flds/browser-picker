// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BrowserPicker",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.0"),
    ],
    targets: [
        .executableTarget(
            name: "BrowserPicker",
            dependencies: ["Yams"],
            path: "Sources/BrowserPicker"
        ),
    ]
)
