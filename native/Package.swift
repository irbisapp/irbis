// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Irbis", platforms: [.macOS(.v14)],
  targets: [
    // Ghostty's terminal engine, MIT. The official build, pinned by checksum.
    .binaryTarget(name: "GhosttyVt", url: "https://release.files.ghostty.org/libghostty-vt/1.1.0/ghostty-vt-1.1.0.xcframework.zip", checksum: "b5f38b438b152a9814ecb17b97b8303e61a56533613034f4486af4395def236a"),
    // Installs updates and checks their signature, MIT. The official build, pinned by checksum.
    .binaryTarget(name: "Sparkle", url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip", checksum: "a2117a9371eae8058cee212525e16c0613b553ab068e66e70642e3b0a3ef9628"),
    // No AppKit or SwiftUI in here, so another platform can use it later.
    .target(name: "CIrbis"),
    .target(name: "IrbisCore", dependencies: ["GhosttyVt", "CIrbis"]),
    .executableTarget(name: "Irbis", dependencies: ["IrbisCore", "CIrbis", "Sparkle"], linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
    // Keeps terminals running while Irbis is closed. Plain C, so that it is small.
    .executableTarget(name: "irbis-keep", path: "Sources/Keep", publicHeadersPath: ".", cSettings: [.headerSearchPath("../CIrbis/include")]),
    .testTarget(name: "IrbisTests", dependencies: ["IrbisCore", "CIrbis"]),
  ],
  swiftLanguageModes: [.v5]
)
