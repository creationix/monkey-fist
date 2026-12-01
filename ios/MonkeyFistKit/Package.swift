// swift-tools-version:6.2
// The game's portable code, with no UI and no third-party dependencies:
// - MonkeyFistCore: the level generator, rules and solvers (Foundation only).
// - MonkeyFistGame: play state, animation, camera and hit-testing (on Core).
// - MonkeyFistAudio: synthesized sound effects and music (AVFoundation).
// The iOS app in ../MonkeyFist.xcodeproj links all three; `swift test` runs the
// parity and game tests on the Mac.
import PackageDescription

let package = Package(
    name: "MonkeyFistKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MonkeyFistCore", targets: ["MonkeyFistCore"]),
        .library(name: "MonkeyFistGame", targets: ["MonkeyFistGame"]),
        .library(name: "MonkeyFistAudio", targets: ["MonkeyFistAudio"]),
    ],
    targets: [
        .target(name: "MonkeyFistCore"),
        .target(name: "MonkeyFistGame", dependencies: ["MonkeyFistCore"]),
        .target(name: "MonkeyFistAudio"),
        .testTarget(name: "MonkeyFistCoreTests", dependencies: ["MonkeyFistCore", "MonkeyFistGame"]),
        .testTarget(name: "MonkeyFistAudioTests", dependencies: ["MonkeyFistAudio"]),
    ],
    swiftLanguageModes: [.v6]
)
