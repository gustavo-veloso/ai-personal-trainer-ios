# B04: signing validation without publication

This workflow validates one Apple Distribution signed device archive. It does not export an
IPA, use App Store Connect credentials, publish to TestFlight, or retain an artifact.

## Operator handoff

1. Obtain independent review of the exact PR head, successful secret-free CI and the owner's
   explicit merge approval.
2. Confirm that the protected `testflight` environment requires the owner as reviewer,
   disables administrator bypass and allows only `main`. The gate checks these settings
   through the read-only GitHub API. Missing or non-false bypass data blocks signing.
3. After merge, copy the approved `main` commit SHA. In Actions, select **iOS signing
   validation**, **Run workflow**, `main`, and enter that SHA.
4. The gate checks the owner, SHA, policy and synthetic tests without signing credentials.
   If it passes, the signed archive job waits for the owner's separate environment approval.
   Check the workflow and commit; reject unexpected requests. The GitHub environment name
   `testflight` does not mean an Apple TestFlight publication.
5. After approval, the macOS job imports the certificate in a temporary keychain, verifies
   the distribution profile, builds a signed device archive and checks its signature,
   embedded profile, entitlements, certificate and arm64 architecture.
6. Check the terminal result. Temporary inputs, keychain, profile, private logs and archive
   are removed. If a stage fails, prepare a narrow, independently reviewed correction.
   Do not weaken the gate, log private inputs or change permissions to force a pass.

## Safety boundary

- Only an owner-initiated manual run on the approved `main` SHA is allowed. Do not rerun
  the same attempt; request a new dispatch.
- Only the three signing inputs reach the signing step. No signing inputs or protected
  environment are used in PR checks or the gate. Never put private inputs in source,
  comments, logs or artifacts.
- The noninteractive macOS security CLI takes passwords in command arguments (see GitHub's
  Apple signing guide). Other processes on that VM could inspect those arguments. Use a
  fresh hosted runner, remove secret variables from subprocess environments, generate a
  random temporary keychain password and never print or retain those arguments. The owner
  must accept this residual runner-local exposure before signing approval. Never use a
  persistent or shared runner.
- The environment approval is separate from PR merge approval.
- Use macOS 15 and Xcode 26.3 from the successful unsigned preflight.
- Discard the signed archive. App icon, product name, release build number, IPA export and
  upload are follow-up tasks. Publication requires new approval.

## Synthetic checks

```sh
bash -n scripts/release/validate_signing.sh
python3 -m unittest discover -s tests/release -v
```

Tests cover synthetic inputs, archive metadata, environment policy, workflow boundaries
and mocked platform-tool failures and cleanup. Only the protected macOS run can prove
that the real Apple signing inputs work.
