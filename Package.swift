// swift-tools-version: 6.0
import PackageDescription

// Companion — a native, on-device meeting companion for Apple Silicon.
// Transcription is Apple's SpeechAnalyzer, summaries are Apple Intelligence
// (FoundationModels), capture is AVFoundation + ScreenCaptureKit, and speaker
// diarization uses FluidAudio's on-device Core ML models.
let package = Package(
    name: "Companion",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "Companion", targets: ["Companion"])
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", branch: "main")
    ],
    targets: [
        .executableTarget(
            name: "Companion",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio")
            ],
            path: "Sources/Companion",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
