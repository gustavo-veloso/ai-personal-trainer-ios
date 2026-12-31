# AI Personal Trainer

Native, local-first iPhone app in Swift and SwiftUI. MIT license. This public repository contains engineering assets and synthetic tests only.

## Phase 0 — distribution proof

Version 0.0.1 (build 1) is a launch screen with the Upplus.ai app name and build number, in Brazilian Portuguese and English. It does not yet store workout data or provide AI coaching. The app does not require a network connection, account, backend, or paid LLM.

### Development

- Open `AITrainer.xcodeproj` in Xcode on macOS. Use the shared `AITrainer` scheme and an iPhone simulator.
- Run the launch UI test with Product > Test or `xcodebuild -project AITrainer.xcodeproj -scheme AITrainer -destination 'platform=iOS Simulator,name=<installed iPhone>' test`.
- The deployment target is iOS 17.0. The owner registered bundle ID `com.gustavoveloso.aipersonaltrainer` in the Apple Developer account. B04 signing validation is complete. TestFlight upload, installation and launch on a physical iPhone remain pending.
- No signing credentials or external dependencies are stored in this repository. Simulator validation is not TestFlight validation.

### Scope

B02 supplies the Xcode project and launch test. B03 supplies the macOS CI. B04 handles Apple Developer signing; B05 validates TestFlight installation. The domain package and storage are deferred to B06.

Keep personal workout records, health data, credentials, and signing material out of the repository and CI.
