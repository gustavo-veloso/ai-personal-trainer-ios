# B05 — First internal beta preparation

B04 signing validation is complete. B05 is not complete until the owner installs
and opens the app on a physical iPhone. An upload is not authorized by this plan.

## Release identity

- Product/display name: Upplus.ai.
- Version: 0.0.1; first build: 1. The three-component version meets Apple's
  documented bundle version format. Confirm that the first build number is
  unused before submission. Increase the build number for subsequent uploads.
- Preserve the approved application identifier, device family and minimum iOS.
- Include the approved original 1024 x 1024 opaque RGB app icon in the
  Xcode asset catalog. The owner approved the initial upward arrow and plus
  design on 2026-12-30. The fitness-themed variants are deferred.
- Keep the launch view minimal and localizable. Verify the app title and build
  label in both supported languages.

## Release readiness sequence

1. Prepare release identity, icon and checks on an isolated branch.
2. Run synthetic metadata checks and secret-free macOS archive and simulator
   tests. Verify the final commit with an independent reviewer.
3. Obtain explicit owner merge approval. The release preparation change must
   not access protected signing inputs or upload credentials.
4. Prepare a separately reviewed export and distribution workflow, limited to
   a manual owner dispatch on an approved, exact main commit. Validate export
   locally on a protected ephemeral macOS runner. Do not retain a signed archive,
   IPA or private signing inputs as public artifacts.
5. Require explicit owner authorization for any upload. Keep publication and
   signing inputs isolated from pull requests and AI review. Verify the
   repository's protected environment and owner approval before the sensitive
   job. Do not add automatic publication, external testing or App Store release.
6. After authorized upload, verify processing and internal testing in App Store
   Connect. Owner installs and opens the build on the physical iPhone; record
   build version and launch result without personal data. Only then close B05.

## Boundaries

The preparation PR does not sign, export or upload an application. The
existing B04 workflow remains signing-validation-only. Do not access or expose
account-specific configuration, credentials or personal training data in PRs,
logs, comments, fixtures or reviewer prompts. No release approval is implied by
source changes, CI, AI review, or a merge.

## References

- Apple: [Bundle version string](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleshortversionstring)
- Apple: [Configure app icon](https://developer.apple.com/documentation/xcode/configuring-your-app-icon)
- Apple: [Upload builds](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)
