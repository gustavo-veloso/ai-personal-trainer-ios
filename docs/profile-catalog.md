# B07 — Profile, catalog and goal history

First app navigation increment after TrainerCore. The owner chooses language,
load unit, experience and optional weekly training days. The device language
and region provide initial presentation defaults; no personal values or
training targets are seeded. Goals are separate from profile preferences;
saving creates a new effective revision and archives the previous one.
Archive does not delete revisions. No training plan is changed by these views.

Catalog version 1 contains 24 stable exercise/variant definitions in English
and Portuguese with muscle, equipment and reference load semantics. New
catalog versions must retain previously allocated identifiers. Search matches
both names and supports the selected muscle. Machine history remains
station-specific; no recommendations or technique instruction are included.

The app links its local TrainerCore package. SwiftData stores a versioned
profile payload in an explicitly local, non-CloudKit container. Save is
explicit, and persistence failure leaves prior state unchanged. Loading an
invalid schema does not erase or overwrite it. Training records and their
schema migration are separate subsequent work.

## Acceptance

- Core unit tests cover stable identifiers, variant separation, search, goal
  version order, archive, profile preferences and serialization.
- Unsigned simulator CI runs domain tests and native UI tests for launch,
  goal creation/relaunch and catalog navigation. A physical device test
  remains required.
- No signing, upload, credentials, analytics, authentication, backend, health
  data, external media, or changes to existing release policy.
- B08/B09/B32 will add the manual workout builder, set confirmation, history,
  continuous rest and restart-safe workout persistence. The beta remains
  owner-only and is not updated by this PR.
