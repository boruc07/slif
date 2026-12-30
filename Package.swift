// swift-tools-version:5.9
// The "project file": three small programs and one shared library.
import PackageDescription

let package = Package(
    name: "Slif",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SlifCore"),                                   // pure logic, no UI
        .executableTarget(name: "Slif", dependencies: ["SlifCore"]), // the menu bar app
        .executableTarget(name: "SlifChecks", dependencies: ["SlifCore"]), // tests
        .executableTarget(name: "ClipDump"),                         // shows what's on the clipboard
    ]
)
