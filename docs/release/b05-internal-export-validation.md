# B05 — Local internal beta export validation

## Scope and approvals

The identity and unsigned build for Upplus.ai 0.0.1 (build 1) passed CI and
independent review. This change prepares a local IPA validation workflow. It
does not upload a build to Apple, add testers, publish the app, or change
repository settings. The workflow is not usable on main until independent
review, successful CI and explicit owner merge approval.

The existing signing workflow remains archive-only. Both entry points share
the same verified archive procedure. The export entry point adds a local-only
manual export with the internal-testing-only option. The standard macOS 15
Intel runner uses Xcode 26.3; the packaged executable must contain ARM64.

## Validation sequence after a separately approved merge

1. Verify the exact current main SHA and the approved PR review and CI.
2. Obtain explicit owner authorization to validate a signed IPA locally.
   In Actions, select **iOS internal beta export validation**, **Run workflow**,
   and main. Enter the approved SHA and confirmation `EXPORT_ONLY`.
3. The secret-free gate checks the dispatch identity, commit, existing
   environment rules and synthetic tests. Reject unexpected deployment
   requests. The protected job requires separate approval from the owner.
   The name of the GitHub environment is not an Apple publication action.
4. The protected job checks the main SHA and policy again. A temporary
   keychain and provisioning profile are used to sign and validate the archive.
5. Xcode exports a local IPA with manual signing, `destination=export`,
   the internal testing only option and the original version/build. If Xcode
   does not advertise that option, the workflow stops.
6. Verify the IPA container, executable architecture, app identity, compiled
   icon, signature, profile, entitlements, certificate and version/build.
   Remove the local IPA, archive, temporary inputs and private logs on exit.
   There are no public artifacts or App Store Connect upload credentials.

The previous B04 runner-local password exposure limitation still applies.
Use only a fresh hosted runner. A successful export is not evidence of an
upload, App Store Connect processing, or installation on an iPhone.

## Future upload (not implemented or authorized)

Use a separate reviewed workflow and approval for internal TestFlight upload.
Confirm the app record, unused build number, internal-only distribution
settings, export evidence and authorized owner before any upload. Validate
processing and install and open the app on the physical iPhone. Keep B05 open
until that installation and launch succeed. No external testers or App Store
release are in scope.

References:

- [Apple: Customize your distribution method](https://developer.apple.com/documentation/xcode/customizing-your-distribution-method)
- [Apple: Distribute your app for beta testing and releases](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)
