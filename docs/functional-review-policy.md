# Controlled review policy — B07 and B08

One isolated policy change enables two separate owner-dispatched Claude
reviews. Each accepts only one specific public PR and its nine listed
file paths. The owner must separately approve merging this policy; it
does not authorize invocation, a product merge, distribution or upload.

- Profile/catalog: PR #39, branch `feat/b07-profile-catalog`, cap 64,000
  bytes of JSON public diff.
- Manual workout: PR #41, branch `feat/b08-manual-workout`, cap 80,000 bytes
  because the complete current diff is nearly 64,000 bytes.
- Each review permits at most three first-attempt manual runs and only
  from trusted main, by the repository owner; no workflow reruns.
- CI must have passed both Swift tests and the unsigned app UI test step
  for the exact current head and the target PR with base main. The
  dependent workout PR must be retargeted after #39 is merged; stacked
  PR CI is development evidence only.
- Only public diff text is sent. The existing credential reference is
  retained; no signing environment, write token or operational Claude
  tools. The validator accepts only bounded structured results and records
  evidence for the exact head. All tests use synthetic fixtures.

An owner approval is required before each product merge and before any
new TestFlight upload. The existing B04/B05/B06 workflows, repository
settings, secrets, signing and upload policy are unchanged.
