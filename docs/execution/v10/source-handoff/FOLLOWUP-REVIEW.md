# Worthkind Student Creators — continuation batch 2

Read this first. This bundle contains the original 39-file review patch and a second, ordered incremental patch. It is not a full checkout or a release. Both patches are local proposals, not pushed. The earlier `CODEX-REVIEW.md` describes the first batch; the statements about missing broadcasts/native sign-in there are superseded only to the extent documented here.

Repository https://github.com/worthkind/Student-creator-; draft PR #94; branch `codex/q1-creator-journey`; exact observed base `d3627327c31d442a1294e89b92c24812022d4c58`. No branch change, remote commit, Actions run, deployment, hosted migration, real enrollment, payment, refund, payout, live provider request, secret change or infrastructure purchase was performed. Preserve PRs #91–93. All synthetic tests use fixtures; no live traffic. Keep review local.

## New functionality

### Q3: general creator broadcasts (not classes)
- New production migration 0026, creator-broadcast API, runtime and worker; broadcast namespace is separate from classes. Verified student host creates original content session, exact-key replay, owner close, verified viewer access, server-derived roles, creator block checks. Dedicated UI and discovery entry reuse existing SRI-pinned LiveKit SDK; host camera/mic/screenshare and viewer receive-only mode. List requires provider-confirmed active host and an unmuted audio/video track, not a scheduled row; UI clears live results after 30 seconds. Service checks exact current Auth session for connected participant IDs, reconciles and removes denied members, closes expired/ineligible rooms and uses durable delayed final cleanup with leases. Existing class adapters preserve default namespace. Provider contract is not provider acceptance.
- Design choices: bounded 12 candidate list, capacity 50 incl. host, max duration 2h, 120-second tokens, 30-second reconciliation schedule (actual removal latency depends on worker capacity). Viewers cannot publish. Dynamic host-approved viewer speaking/sharing, live event reports/moderation and large-scale discovery pagination are not finished. Provider outages can make list unavailable. Check SDK enum/response details, room limits and provider revocation behavior against real sandbox after approval. No guarantee of immediate revocation or atomic external side effects.
- App flags default off: `STUDENT_CREATORS_BROADCASTS_ENABLED`, `STUDENT_CREATORS_BROADCAST_SCHEMA_READY`, `STUDENT_CREATORS_BROADCAST_WORKER_READY`; existing hosted production/LiveKit gates and origin required. Separate `STUDENT_CREATORS_BROADCAST_CLEANUP_ENABLED` lets cleanup remain available when creation disabled. SQL activation default false. Do not enable in a hosted environment.

### Q2: payout dispatch safety
- Migration 0027 introduces one-use, exact lease/amount/recipient/reference-bound dispatch authorization immediately before provider initiation. Existing historical attempted transfers are marked guarded, so no new POST permission. Recheck policy, independent reviewers, recipient validity, eligibility, balance, and lease. Missing/unavailable/denied authorization means no external POST; only verify existing reference. This is safer fail-closed behavior, not an atomic transaction across database and payment provider. A lost permit may require manual review rather than retrying a payment. Existing finance schema/settlement/refund code retained. No commercial terms changed. SQL negative cases written; success against a fully funded ledger and concurrent permit claim still need disposable database coverage. Settlement/reversal and independent bank confirmation still require end-to-end verification. Paid text-post checkout remains unfinished.

### Q4: native account
- Native Android Activity, memory-only transport/session client, exact HTTPS origin, fixed routes, bounded UTF-8 JSON, scoped cookie, refresh rotation with same owner, no tokens persisted in UI, no WebView. Invited sign-in, account refresh/status, private onboarding request, document picker and owner evidence upload through existing web APIs, sign-out uncertainty, stale response denial. Activity is not exported; screenshot protection and private data cleared from visible UI on background. Gradle property `nativeAccountEnabled` defaults false and requires configured catalog origin, so existing internal catalog behavior is preserved. No release variant created. Added JVM checks to current Android local script (including prior response recheck test).
- Native feature requires full Android build and physical-device tests. The client supports only current invited login; invitation and recovery UX, versioned evidence resubmission, native creator composition, payments, protected video, social/live, process-death secure recovery, accessibility and release acceptance remain incomplete. Memory-only session intentionally does not persist across process death. No Play payment activation.

## Migration order

Existing 0021/0022 untouched. Apply only in a disposable database after prerequisites and review: 0023 text posts; 0024 identity resubmission; 0025 message idempotency; 0026 creator broadcasts; 0027 payout dispatch boundary. 0027 requires full W07 finance/transfer SQL chain; it does not activate a payout gate. Full migration inventory and installed-schema reconciliation unrun. Minimal prior disposable script now includes 0026. `db/tests/payout_dispatch_boundary.sql` must run in the separate full finance disposable harness; never against hosted Supabase. SQL tests are written but unexecuted. Add positive/concurrent payout authorization and full worker integration checks before considering accepted.

## Actual new verification

- Broadcast API, cleanup and provider adapter tests: 14/14 passed in combined isolated-source run (actual domain and adapter files, injected synthetic network). Initial adapter tests 0/3 before correction. Initial API attempt failed to import absent new module; not a behavior regression result.
- Payout worker tests: 7/7 passed, including 5 existing and 2 new regression cases (0/2 before fix). Missing runtime configuration dependencies isolated with included throw-only loader, not actual runtime configuration coverage.
- Android: 58 JVM assertions passed with Java --release 17, synthetic HTTP connection objects. Android Activity/Gradle/instrumentation unrun.
- 14 complete JS/MJS syntax checks; 6 complete JSX syntax transpilation checks (not full build). Two Bash runners syntax checked. git diff --check, forward apply and reverse apply check passed on reconstructed fixture after preceding overlapping patch changes. Two existing files (MainActivity.java and HostedLearningWorkspace.jsx) use exact context excerpts; others use complete verified source or preceding patch. Actual full checkout checks mandatory.
- Earlier batch separately passed 37 Node tests and 35 JVM checks; do not add them to the full repository baseline or treat as one combined run. Starting SHA prior 615/615 full tests/11/11 Actions remains baseline only. No full repository clone, PostgreSQL, Docker, Android SDK, full application dependencies here. No fresh CI evidence or hosted/provider acceptance.

## Exact review procedure

Extract into directory outside repository and set `bundle` to absolute path. Inspect both patches. On a clean actual checkout at exact base:

```bash
bash "$bundle/preflight-v2.sh" "$PWD"
git apply --whitespace=error-all "$bundle/worthkind-q1-q4-d362732-review.patch"
git apply --check "$bundle/followup-d362732.patch"
git apply --whitespace=error-all "$bundle/followup-d362732.patch"
git apply --reverse --check "$bundle/followup-d362732.patch"
git diff --check
node --test packages/hosted-core/test/creator-broadcast-api.test.mjs packages/hosted-core/test/creator-broadcast-cleanup.test.mjs packages/livekit-provider/test/livekit-broadcast-adapter.test.mjs
node --test packages/hosted-core/test/payout-transfer-worker.test.mjs packages/hosted-core/test/payout-dispatch-boundary.test.mjs
bash scripts/test-android-catalog.sh
npm test
npm run build --prefix apps/web
node --test scripts/migration-inventory.test.mjs
```

Do not use isolation loader in real checkout. Review first batch instructions for remaining targeted and disposable/browser checks, integrate the payout SQL test into the full finance harness. Check Android internal builds both with flag off and with approved synthetic test origin and flag on; no provider calls. Inspect `git diff`, all new files (`git status --short`), and secret scan. No push. If reverting locally, reverse followup first, then original; do not reset unrelated edits. No hosted migration rollback attempted.

## Remaining product scope

Q1 integration/SQL/browser evidence and text/video unified discovery; Q2 paid text/content commerce, full ledger/refund/payout reconciliation and bank evidence; Q3 host-controlled viewer participation, campus events, marketplace, public/private community completeness and social retry recovery; Q4 native feature parity, real device/accessibility/restore/worker/provider acceptance. Q1–Q4 are not accepted. A full clone with database and Android toolchain is the immediate prerequisite to validating these cross-module changes. Founder approval remains required for hosted acceptance, live services and deployment.
