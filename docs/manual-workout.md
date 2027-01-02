# B08 / B09 / B32 — Manual workout beta candidate

This dependent increment is for owner testing only after the approved release
gate. Create a plan by choosing exercises and manually selecting sets,
rep range and rest per exercise. The plan can be reused next time. No generated
training suggestions or personal defaults. Reorder, mid-session plan changes,
warmups, exercise substitution, corrections, export, and an expanded catalog
are subsequent work.

During a session, each exercise shows its set rows and previous comparable
confirmed data in gray. Current input is separate, green, and explicitly
confirmed; clearing a field restores the reference placeholder without
copying its value. Notes remain optional. Unit is fixed for the session.
Machine/cable/Smith history requires a named stable station; naming the same
equipment differently starts separate history. The label must be supplied by
the owner. Unknown station never implies comparison.

Rest starts when the set is confirmed. The timer uses the persisted wall-clock
timestamp, displays remaining time in green and extra time in red, and has no
pause. The owner taps Start next set to end rest and record elapsed seconds.
An invalid negative clock interval is rejected; arbitrary forward clock
changes cannot be distinguished from actual elapsed time after termination.
No sound/notifications in this increment. No final rest is measured if there
is no next-set action. Finish saves confirmed sets even if some planned sets
are incomplete; empty sessions can be cancelled.

A separate SwiftData record stores versioned workout state, including drafts,
confirmed sets, active rest and completed sessions. Persistence occurs on
each valid input change or confirmation, with rollback on error. History
only presents confirmed sets. No network, health recommendations or telemetry.
No actual device smoke tests have been run yet.

CI tests use synthetic data and unsigned simulator build only. Both CI and
controlled Claude review must pass, and owner approval must precede merge.
Physical-device test, privacy/data export and feature feedback remain
separate work. Product-learning proposal #34 is not yet implemented.
