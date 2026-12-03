# Per-patch reconciliation

Classification compares every path changed by each exact replayed patch with its declared tree, final V10 tree and current integration contents. Earlier postimages changed by later patches are explicitly superseded, not applied twice. Exact hashes establish presence, not semantic correctness. Adapted paths preserve newer branch changes or deliberate canonical integration/fixture corrections and require the tests/review recorded in the integration ledger. New migration 0034 and integration-only files are additional, not falsely attributed to one of the ten patches.

Base: `d3627327c31d442a1294e89b92c24812022d4c58`. Final pristine V10 tree: `dacc0f86e6a16a2ebd8aac83f0f88d55cea4468b`. Archive SHA-256: `aa1676e303ae36475ddb97fb0a8f1eba0139c49a880f201adda608364aafcd4f`.

| Patch | Exact final postimages | Superseded by later V10 | Adapted |
|---|---:|---:|---:|
| 1. `worthkind-q1-q4-d362732-review.patch` | 21 | 12 | 6 |
| 2. `followup-d362732.patch` | 16 | 16 | 2 |
| 3. `third-batch.patch` | 1 | 7 | 0 |
| 4. `fourth-batch.patch` | 5 | 11 | 0 |
| 5. `fifth-batch.patch` | 12 | 6 | 0 |
| 6. `sixth-batch.patch` | 9 | 6 | 0 |
| 7. `seventh-batch.patch` | 3 | 6 | 0 |
| 8. `eighth-batch.patch` | 14 | 0 | 3 |
| 9. `ninth-batch.patch` | 5 | 0 | 0 |
| 10. `tenth-batch.patch` | 17 | 0 | 1 |

## Adapted final paths

A non-exact result is not silently marked already integrated. Read the actual current source and regression evidence. Original patch receipts remain in the archive intake directory.

### Patch 1

- `apps/web/app/HostedSocialWorkspace.jsx`
- `apps/web/app/creators/[creatorId]/page.jsx`
- `apps/web/lib/hosted-creator-client.mjs`
- `apps/web/lib/hosted-creator-client.test.mjs`
- `packages/hosted-core/src/hosted-social-api.mjs`
- `packages/hosted-core/test/hosted-social-api.test.mjs`

### Patch 2

- `apps/web/app/HostedDiscovery.jsx`
- `apps/web/app/create/page.jsx`

### Patch 8

- `apps/web/app/TextPostWorkspace.jsx`
- `apps/web/e2e/creator-text-posts.spec.mjs`
- `db/tests/paid_text_commerce.sql`

### Patch 10

- `db/tests/student_groups.sql`

## Meaning and limits

The four original merge conflicts were text workspace, Create page, creator profile and migration 0023. V10 text owns canonical storage/rights/review/commerce; 0034 ports prior engagement. Other adaptations include current-session/security corrections, keyed messaging, independent report queues, exact cursors, feed deduplication, preserved disabled UI and current tests. Source-handoff documents are historical; execution checkpoints are intentionally updated rather than byte-equal. This table is a path-level accounting, not a fresh security review, installed migration audit or accepted delivery percentage.
