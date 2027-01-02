# Upplus.ai 0.1.0 (build 2) — owner-only functional beta candidate

## Scope and evidence

Version 0.0.1 (build 1) validated installation and launch on the owner's physical iPhone. Offline launch remains open in #12. B07 merged after independent review and CI. B08/B09/B32 merged in PR #41 after owner approval, unsigned [CI](https://github.com/gustavo-veloso/ai-personal-trainer-ios/actions/runs/53218446713) and [Claude review](https://github.com/gustavo-veloso/ai-personal-trainer-ios/actions/runs/53221267573).

This candidate has the same registered bundle ID, app name, app icon and iOS 17.0 target. It adds the version and build number only to the approved functional app. Keep all personal data on the device. No AI-generated plan, cloud sync, telemetry, external tester or public release. Do not claim App Store approval or device compatibility beyond actual evidence. Xcode 26.3 is retained from the passing CI; Apple reported an SDK requirement for future deliveries (track the notice before its deadline).

## Simulator CI correction

The first two attempts of [functional preparation CI](https://github.com/gustavo-veloso/ai-personal-trainer-ios/actions/runs/53224815764) passed the release-policy and TrainerCore tests, but XCTest timed out at different UI queries on the Intel runner. The second attempt passed goal persistence and the version check, then timed out while tapping the workout add button. This is consistent with a simulator responsiveness problem; it does not establish the root cause or device behavior. Use an Apple silicon macOS runner and wait for simulator boot completion before running the same full UI test class. Keep the unsigned device archive and all release gates mandatory. No automatic retries or signing are introduced. A new CI run and independent review are required.

## Release gates (no release authorization in this document)

1. Pass Functional beta preparation CI (synthetic release policy, TrainerCore, UI on simulator, and unsigned arm64 device archive). Obtain independent review of the exact release PR head and separate owner approval to merge.
2. After merge, verify the release PR merge commit is current main. Ask for separate approval for local signed export only. On main run **iOS functional beta export validation** with expected_sha set to that merge commit, ci_run_id set to the successful functional preparation CI run and confirmation EXPORT_FUNCTIONAL_BUILD_2_ONLY. Approve the protected testflight environment for that run only. The CI and PR evidence must match the approved main commit. No upload occurs, no IPA is retained.
3. Only after successful local export, obtain separate explicit authorization for internal TestFlight upload. Confirm the App Store Connect app, unused 0.1.0 build 2 and owner-only testing (no other internal testers, external testers, links or automatic groups containing other users).
4. On main run **iOS functional owner-only TestFlight upload**, with expected_sha set to the same main commit, export_run_id set to the successful exact-commit export run, owner_only_confirmed checked, and confirmation UPLOAD_FUNCTIONAL_INTERNAL_ONLY_BUILD_2. Approve the protected environment for that run only. Do not retry automatically after any upload error; inspect Apple processing and request a new decision. No additional users, permissions or App Store submission.
5. After Apple processing, verify the build is marked Internal before assigning it to the owner-only group. Install or update via TestFlight. Do not delete the existing app to update.

## First device acceptance (owner feedback, not yet verified)

- Open the installed update. Verify 0.1.0 (build 2), then disable Wi-Fi and cellular and relaunch.
- Create or edit a goal and preferences. Choose exercise, load unit, sets, reps and rest target; start a manual workout.
- Record a set, lock the phone and reopen during rest. Confirm the timer continues and elapsed rest is recorded on next-set start.
- Confirm several sets, finish and view history. Relaunch. Start the same exercise and verify the previous comparable values stay separate from current drafts.
- Report any data loss, wrong timing, unexpected navigation or inaccessible fields. Do not send private workout data to GitHub or CI; use synthetic reproductions.
- Test real device updates and offline behavior before field-test completion. The first functional version is not the complete Phase 1 MVP; B10–B14 (rules, corrections, charts, export and field testing) and feature learning remain open.
