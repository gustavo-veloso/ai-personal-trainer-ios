# B04: signing validation without publication

## Scope

This change prepares one manual validation of an Apple Distribution signed device archive.
It does not export an IPA, use the App Store Connect API, publish to TestFlight, or retain
an archive as an Actions artifact. A successful check does not grant release authorization.

## Review and checks

1. Review the exact PR head independently and wait for the secret-free signing preparation
   check to pass. Obtain the repository owner's explicit merge approval.
2. On the repository's protected `testflight` environment, confirm that the required
   reviewer is the owner, approval is required, administrator bypass is disabled, and only
   the `main` branch can deploy. The signing workflow checks the reviewer and branch policy
   with read-only Actions API access. It requires an explicit false administrator-bypass value.
   If the API omits this field, validation stops. Do not weaken protection rules or the check.
3. After the approved PR is merged, copy the exact approved `main` commit SHA.
4. In Actions, select **iOS signing validation**, select **Run workflow**, select `main`,
   and enter the exact commit SHA. The first job has no signing credentials. The first job
   checks the owner, SHA, protected environment policy, and synthetic tests.
5. If the first job passes, the signed archive job waits for the required environment
   approval. Check the workflow and commit before approval. Reject an unexpected request.
   The environment is named `testflight`; this GitHub deployment record is not an Apple
   TestFlight publication. The job does not contact App Store Connect for upload.
6. After approval, the macOS job imports the certificate into a temporary keychain, checks
   the distribution profile, archives the app with manual signing, and verifies the code
   signature, embedded profile, entitlements, certificate, and arm64 architecture.
7. Check the terminal result. The runner deletes its temporary signing inputs, profile,
   keychain, logs and signed archive. No private diagnostic log is retained. If a stage fails,
   inspect the stage name and prepare a narrow correction for independent review. Do not
   disable signing checks, log private inputs, or change environment permissions to force a pass.

## Safety boundary

- Only an owner-initiated manual run on the approved `main` SHA is permitted. A rerun of the
  same workflow attempt is not permitted; request a new owner-approved dispatch instead.
- No signing secrets or protected environment are used in pull request checks or the gate job.
- Only the specific three signing inputs are passed to the signing step. The Apple upload
  credentials are not referenced. No credential values or account-specific configuration
  belong in source files, issue comments, shared logs, or artifacts.
- The noninteractive macOS security CLI takes passwords in command arguments (see GitHub's
  Apple signing guide). Other processes on that VM could inspect those arguments. The step
  uses a fresh hosted runner, removes the secret variables from child environments, creates
  a random temporary keychain password, and never prints or retains those arguments. The owner
  must accept this residual runner-local exposure before approving signing. Do not use a
  persistent or shared runner.
- The environment's required approval is a separate decision from PR merge approval.
- The signing job uses the macOS 15 runner and Xcode 26.3 from the validated unsigned preflight.
- The signed archive is deliberately discarded. App icon, product name, release build number,
  IPA export and App Store Connect upload are follow-up release work. Require a new approval
  before publication.

## Synthetic checks

```sh
bash -n scripts/release/validate_signing.sh
python3 -m unittest discover -s tests/release -v
```

The synthetic checks cover input and archive checks, environment gate rules, and the workflow
boundary, including mocked platform-tool failure and cleanup paths. They do not demonstrate that real Apple signing inputs work. The actual signed
archive result is the evidence of the protected validation.

