// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "IndexTTS2Demo",
    platforms: [.macOS("15.0"), .iOS("18.0")],
    dependencies: [
        .package(url: "https://github.com/soniqo/speech-swift", branch: "main"),
    ],
    targets: [
        .executableTarget(
            name: "IndexTTS2Demo",
            dependencies: [
                .product(name: "IndexTTS2TTS", package: "speech-swift"),
                .product(name: "KokoroTTS", package: "speech-swift"),
                .product(name: "F5TTS", package: "speech-swift"),
                .product(name: "CosyVoiceTTS", package: "speech-swift"),
                .product(name: "FishAudioTTS", package: "speech-swift"),
                .product(name: "AudioCommon", package: "speech-swift"),
            ],
            path: "Sources/IndexTTS2Demo"
        ),
        .executableTarget(
            name: "SmokeTest",
            dependencies: [
                .product(name: "IndexTTS2TTS", package: "speech-swift"),
                .product(name: "AudioCommon", package: "speech-swift"),
            ],
            path: "Sources/SmokeTest"
        ),
        .testTarget(
            name: "IndexTTS2DemoTests",
            dependencies: ["IndexTTS2Demo"],
            path: "Tests/IndexTTS2DemoTests"
        ),
    ]
)
