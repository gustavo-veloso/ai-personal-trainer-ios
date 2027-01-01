# B06 — Domain foundation

Scope: a pure Swift package, without application UI or persistent storage.
The existing launch-only app, signing, and upload configuration remain unchanged.
This increment is not a new TestFlight release.

## Domain rules

- A recorded load preserves its original amount, unit, and basis. An unknown
  amount is distinct from zero. Convert values only for display.
- An exercise variant has stable identity. A machine-station reference must be
  known and equal for comparable machine-stack histories.
- Planned sets, prior confirmed sets, current drafts, and confirmed results are
  separate types. Only explicit confirmation creates a confirmed result.
- A completed session preserves its own confirmed results. The previous-session
  lookup excludes drafts, warmups, active sessions, future sessions, and
  incompatible exercise variants.
- Unknown RIR is not zero. The 4+ value is not an exact integer.
- Rest targets belong to exercise prescriptions. Actual elapsed rest and
  overtime are separate measurements. There is no pause state, per #26.
  B32 will implement timer runtime, suspension/relaunch, persistence and alerts.
- Codable decoding of confirmed records enforces the same validation as
  creation. The persistence adapter and schema migration belong to a subsequent
  increment. Do not claim offline recovery until those tests pass.

## Validation

Run from the repository root with Swift 5.9 or newer:

```sh
swift test --package-path Packages/TrainerCore
```

The added PR workflow checks the exact head in a read-only, secret-free job.
Use synthetic fixtures only. No personal health data, credentials, upload,
telemetry, or external dependencies are required.

## Remaining work

B07: profile, exercise catalog and versioned goals (#27).
B08/B09/B32: a runnable workout flow, the simultaneous set grid (#25),
exercise-specific continuous rest timer (#26), and local persistence.
Product learning: the separate private feedback proposal (#34) is not
implemented in this package; the owner must review feature eligibility and
prompt cadence before activation. The release gate #21 remains in effect.
Independent review and owner approval remain mandatory before merging.
