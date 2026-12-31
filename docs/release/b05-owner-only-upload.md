# B05 — Owner-only internal TestFlight upload preparation

## Evidence and scope

The signed local IPA validation succeeded on main commit
`87e2df2bb2210042d7ee536d6e8bd513bcdc51e1`, Actions run
[53006507581](https://github.com/gustavo-veloso/ai-personal-trainer-ios/actions/runs/53006507581).
No IPA was retained or uploaded. This PR prepares the separate upload workflow.
It does not authorize an upload, new permissions, external testing, or App Store release.

The shared export procedure still creates and verifies a local IPA with
`testFlightInternalTestingOnly=true`, manual signing, and version 0.0.1 build 1.
The original B04 and B05 entry points do not upload. The new entry point uses
Apple altool to validate and upload that same verified IPA once. No tester,
review, or release API calls occur. Only the protected job receives upload
credentials; the private key is removed from child-process environments before
building, written to the ephemeral work directory only after IPA validation,
and removed on exit. No public artifacts or private logs are retained.

## Owner checks (before upload)

1. Verify the app record in App Store Connect and the bundle ID. Confirm that
   version 0.0.1 build 1 has not previously been uploaded. Do not reuse a build
   number, even if an upload reported an error.
2. On the TestFlight tab, ensure only the owner can receive the build: no other
   internal testers or automatic distribution to any group with other users;
   no external testing or public links. Prefer an owner-only group with manual
   build assignment. Do not grant administrative roles to testers.
3. Confirm the existing API key is authorized for this app and upload only to
   its intended scope. No change to key permissions is part of this PR.
4. Obtain successful secret-free CI, independent Claude review of the exact PR
   head, and explicit owner approval for merge. Obtain a separate explicit
   owner authorization for upload. Select the new manual workflow on main,
   enter the exact approved SHA, tick the owner-only confirmation only if the
   checks above are true, and enter `UPLOAD_INTERNAL_ONLY_BUILD_1`.
5. Approve the protected `testflight` environment for this specific run only.
   The gate verifies the previous local validation, the exact current main
   commit and expected environment protections. A second check runs before
   credentials reach the final step.

## Post-upload checks

A successful altool exit is not evidence of Apple processing or installability.
Check the build in App Store Connect after processing. Confirm its **Internal**
indicator before adding the build to the owner-only group. If it is missing,
do not distribute the build or submit it for review. Stop and investigate.
Verify compliance questions truthfully if Apple requires them. Install using
the owner's TestFlight account and open the app on the physical iPhone.
B05 is complete only after the owner verifies installation and launch.

If Apple validation or upload fails, do not automatically retry. Check the
App Store Connect build record and delivery status first; an error may occur
after an upload has been accepted. The uploader uses the currently supported
altool interface; the synthetic tests do not verify real Apple communication,
the API key role, Apple processing, or the internal indicator. These remain
runtime/owner verification steps.

References:
- https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases/
- https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/
- https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/
