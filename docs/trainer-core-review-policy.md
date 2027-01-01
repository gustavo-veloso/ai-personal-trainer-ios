# B06 — Controlled independent review policy

This proposal enables a bounded manual review of public PR #36 only.
It does not authorize a merge, invocation, or release. The existing B04/B05
workflows, action permissions settings, signing and upload configuration
are unchanged.

1. Verify successful B06 TrainerCore CI for the exact current PR head.
2. Obtain explicit owner approval to merge this isolated review policy.
3. On trusted main, the owner manually dispatches the new Claude review
   with the exact PR #36 head SHA and successful CI run ID.
4. The gate validates the current open PR and CI result. It allows only
   the five specified public files, a bounded diff, and up to three
   first-attempt manual invocations.
5. Claude receives the public patch as data only. The action uses the
   existing approved credential configuration, has no signing environment
   or write permission, and must return the structured review result with
   no operational tool calls. The validator fails closed.
6. Record the verdict for the exact head on the workflow summary. If a
   finding needs correction, correct it and repeat CI/review within the
   approved limit. Do not merge until the owner grants separate approval.

The policy CI uses synthetic mocked responses only. It never invokes Claude
or reads any credential. The actual runtime integration is not proven by
synthetic tests. No upload, private data, or broader review scope is allowed.
