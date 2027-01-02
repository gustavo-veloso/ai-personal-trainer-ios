# Upplus.ai — AI Personal Trainer

Native, local-first iPhone app in Swift and SwiftUI. MIT license. This public repository contains engineering assets and synthetic tests only.

## Functional beta candidate

Version 0.1.0 (build 2) is a candidate for owner-only internal TestFlight testing. The original 0.0.1 build 1 was installed and opened on a physical iPhone. The new build still requires independent review, owner merge approval, local signed export validation, separate upload approval and physical-device acceptance.

The functional app includes profile and versioned goals, exercise catalog, manual workout planning, explicit set confirmation, comparable historical references, continuous rest timer and local workout history. No AI-generated plan, network, account, backend or paid LLM is required. No public distribution, external testers or telemetry is enabled.

- Open AITrainer.xcodeproj in Xcode on macOS. Use the shared AITrainer scheme and an iPhone simulator.
- Run TrainerCore tests with swift test --package-path Packages/TrainerCore.
- Run UI tests through Product > Test and release-policy tests with python3 -m unittest discover -s tests/release -v.
- The deployment target is iOS 17.0. The bundle ID is com.gustavoveloso.aipersonaltrainer.
- See [functional release gates](docs/release/functional-beta-0.1.0.md).
- Keep personal workout records, health data, credentials, and signing material out of the repository and CI.
