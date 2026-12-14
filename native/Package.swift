// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "headroom",
  platforms: [.macOS(.v13)],
  products: [.executable(name: "headroom", targets: ["headroom"])],
  targets: [
    .target(name: "HeadroomCore", linkerSettings: [.linkedLibrary("sqlite3"), .linkedFramework("IOKit")]),
    .executableTarget(name: "headroom", dependencies: ["HeadroomCore"]),
    .testTarget(name: "HeadroomCoreTests", dependencies: ["HeadroomCore"]),
    .testTarget(name: "HeadroomTests", dependencies: ["headroom", "HeadroomCore"]),
  ],
  swiftLanguageModes: [.v5]
)
