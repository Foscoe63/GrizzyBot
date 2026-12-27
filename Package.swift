// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GrizzyBot",
    platforms: [
        .macOS(.v15)
    ],
    dependencies: [
        .package(url: "https://github.com/getsentry/sentry-cocoa", from: "9.24.0"),
        // In-app MLX inference (the Local MLX provider). MLXLLM / MLXLMCommon
        // moved out of mlx-swift-examples into this package; it deliberately
        // does not depend on swift-transformers, so the tokenizer bridge below
        // is supplied by the consumer through the MLXHuggingFace macros.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", from: "3.33.0", traits: []),
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.3.0"),
        // On-device Whisper dictation.
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift", from: "1.1.1"),
    ],
    targets: [
        // Core domain logic (models, cron, catalog, LLM agent runtime, store).
        // No SwiftUI here so it stays unit-testable.
        .target(
            name: "GrizzyBotCore",
            path: "Sources/GrizzyBotCore"
        ),
        // The MLX runtime behind the Local MLX provider. Isolated in its own
        // target so GrizzyBotCore — and its tests — stay free of the MLX and
        // tokenizer dependencies; the app installs the generator at launch
        // through `MLXRuntime.register`.
        .target(
            name: "GrizzyBotMLX",
            dependencies: [
                "GrizzyBotCore",
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ],
            path: "Sources/GrizzyBotMLX"
        ),
        // The macOS SwiftUI app.
        .executableTarget(
            name: "GrizzyBot",
            dependencies: [
                "GrizzyBotCore",
                "GrizzyBotMLX",
                .product(name: "Sentry", package: "sentry-cocoa"),
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
            ],
            path: "Sources/GrizzyBot",
            exclude: [
                "Info.plist",
                "Resources/AppIcon.icns",
                "GrizzyBot.entitlements",
                "GrizzyBot.Release.entitlements",
            ],
            resources: [
                .process("Assets.xcassets"),
                // Vendored browser runtimes for the artifact frame. Copied, not
                // processed, so the directory name survives into the bundle —
                // ArtifactSchemeHandler looks them up by subdirectory.
                .copy("Resources/ArtifactRuntime"),
                // Theme backdrop images. Copied, not processed, so the
                // directory name survives into the bundle — ThemeBackdrop
                // looks them up by subdirectory.
                .copy("Resources/Themes"),
                // Bot avatar pictures, looked up in `Critters` by CritterImages.
                .copy("Resources/Critters"),
            ]
        ),
        .testTarget(
            name: "GrizzyBotCoreTests",
            dependencies: ["GrizzyBotCore"],
            path: "Tests/GrizzyBotCoreTests"
        ),
        // Opt-in: downloads a small model from Hugging Face and runs it, so
        // it only executes when GRIZZYBOT_MLX_INTEGRATION=1 is set.
        .testTarget(
            name: "GrizzyBotMLXTests",
            dependencies: ["GrizzyBotMLX", "GrizzyBotCore"],
            path: "Tests/GrizzyBotMLXTests"
        ),
        // `grizzybot-cli`: a command-line client for a running app's control plane. Not named
        // `grizzybot` because that collides with the `GrizzyBot` binary on a case-insensitive disk.
        // SwiftPM only: `swift build -c release --product grizzybot-cli`; symlink it as `grizzybot`.
        .executableTarget(
            name: "grizzybot-cli",
            dependencies: ["GrizzyBotCore"],
            path: "Sources/GrizzyBotCLI"
        ),
        .executableTarget(
            name: "GrizzyBotRoutineAgent",
            dependencies: ["GrizzyBotCore"],
            path: "Sources/GrizzyBotRoutineAgent",
            exclude: ["com.grizzybot.routine-agent.plist"],
            linkerSettings: [
                .linkedFramework("AppKit"),
            ]
        ),
    ]
)
