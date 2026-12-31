// swift-tools-version:5.9
import Foundation
import PackageDescription

// `FEATHERSHELL_SELFTEST=1 swift build` adds the automated self-test; normal builds leave it out.
let selfTest = ProcessInfo.processInfo.environment["FEATHERSHELL_SELFTEST"] == "1"

let package = Package(
    name: "Feathershell",
    platforms: [.macOS(.v14)],
    dependencies: [
        // 1.99 and later need Swift 6.2.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", "1.21.0"..<"1.99.0")
    ],
    targets: [
        .executableTarget(
            name: "Feathershell",
            dependencies: ["SwiftTerm"],
            swiftSettings: selfTest ? [.define("SELFTEST")] : []
        )
    ]
)
