// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Cue", platforms: [.macOS(.v14)],
  targets: [
    // Ghostty's terminal engine, MIT. The official build, pinned by checksum.
    .binaryTarget(name: "GhosttyVt", url: "https://release.files.ghostty.org/libghostty-vt/1.1.0/ghostty-vt-1.1.0.xcframework.zip", checksum: "b5f38b438b152a9814ecb17b97b8303e61a56533613034f4486af4395def236a"),
    // No AppKit or SwiftUI in here, so another platform can use it later.
    .target(name: "CCue"),
    .target(name: "CueCore", dependencies: ["GhosttyVt", "CCue"]),
    .executableTarget(name: "Cue", dependencies: ["CueCore", "CCue"]),
    .testTarget(name: "CueTests", dependencies: ["CueCore", "CCue"]),
  ],
  swiftLanguageModes: [.v5]
)
