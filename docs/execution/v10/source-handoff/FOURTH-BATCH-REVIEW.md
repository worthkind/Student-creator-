# Worthkind Student Creators cumulative continuation, batch 4

Repository: https://github.com/worthkind/Student-creator- ; draft PR https://github.com/worthkind/Student-creator-/pull/94 ; branch `codex/q1-creator-journey`. Starting SHA `d3627327c31d442a1294e89b92c24812022d4c58` observed again 2026-11-30 through read-only GitHub connector. PR open, draft, unmerged. Main base observed `1f3a9e9bd4d5ab333921fa5940d55f0dff9fc48d`. No remote mutations, Actions triggers, deployment, hosted schema changes, real provider operations, enrollment, secret changes or expenditure. Preserve PRs 91–93. This is review code, not acceptance.

## Input and scope

Recovered actual `worthkind-q1-q4-review-v3.zip` (125536 bytes). Archive and all three original patch hashes verified; original patch bytes unchanged. Reconstructed complete added-file post-images from the ordered patch sections, plus exact-commit source read for bounded response and payout worker. Git blob hashes for those base files respectively `868905852a3b5ac49093ccc08955cd932b5e7563`, `32ca8bb06bfae72c4292613141c0a091938d2790`; worker post-followup `7988f8fcf28f9b15990b6bf7be6f5dc7d1a68a13`. Direct git remote access failed DNS. Read repository instructions, continuation handoff, delivery contract, Q1 validation, provider checkpoint and portions of three architecture docs through exact-commit reads; some connector output truncated. This is not a full source/architecture or migration dependency audit. User explicitly authorized independent work across quarters; no activation/release gates bypassed. Work concentrated on existing patch modules with complete available source instead of recreating missing repository functionality. Previous reports remain historical, not current acceptance.

## Implemented, locally reviewed

**Q1**: signed text discovery now rechecks actor identity after student authorization, re-reads permission-filtered text projection and suppresses changed/removed content; final session recheck before response. Changes add query latency; authorization is not atomic with future database mutations. Regression covers stale visibility/session.

**Q2**: payout worker requires actual strings for identifier/reference/recipient/provider-code validation. Only recognized, structurally valid verification outcomes enter durable observation; malformed/unknown outcome remains unknown, reservation retained, no retry of an uncertain provider POST. Preserves existing dispatch permits, policy and activation gates. No commission, payout timetable or refund policy invented. Tests use throw-only isolation for unavailable configuration dependencies, not a real provider or payment environment.

**Q3**: host-only roster and durable per-broadcast viewer removal, reusing the same broadcast API/command and worker. Database locks broadcast row, checks active eligible host, denies self-removal, records unique (broadcast_id,user_id) plus exactly-once audit, restricts direct table access and denies subsequent list, grant and service participant authorization across Auth sessions. API records denial first, then attempts provider removal of each observed target session. 202 on uncertain provider completion; existing reconciliation worker rechecks allowlist. No guarantee of immediate disconnect or atomicity across provider and database. Provider tokens already issued before removal may remain usable until revocation, worker removal or expiry. A final session check is not a transaction with DB or provider. No new provider callback. Host roster projects user IDs only; UI presents truncated IDs, not resolved profile names. Limit 500 removals per room, provider roster max 50 inherited, removal fanout 10 at a time are engineering choices, not user business policy. No host-controlled audience speaking/screen share in this patch. Viewer role remains receive-only. `0028` must be installed and tested before any broadcast schema readiness gate can be approved; no separate activation flag added. Old schema does not recognize remove action. Existing gates stay off. SQL tests include cross-session denial, direct privilege denial, replay and separate concurrent transactions, not executed.

**Q4**: native refresh rotation serialized by dedicated lock (network I/O outside account state monitor). Discard/generation checks and stale bearer 401 handling prevent a delayed request from discarding a replacement session. Native identity replacement uses current bearer, fixed existing `/api/identity/resubmission` route, bounded JSON and explicit confirmation. Current account snapshot determines whether to offer replacement; server remains authoritative. Re-read account and verify successor present before success UI. No auto-approval, enrollment, new secrets or private persistence. Existing native build flag remains off by default. Activity compilation and lifecycle testing pending. Strict worker cleanup identity/lease claim type validation rejects coercible arrays.

## API contracts

Existing authenticated broadcast POST, exact allowed origin, JSON <=4096 bytes, JWT bearer and server-side active eligibility. `{"action":"participants","id":"<broadcast uuid>"}` -> 200 list of `{userId}` authorized current viewer identities only, owner denied to other actors; no Auth session ID returned. `{"action":"remove","id":"<broadcast uuid>","userId":"<viewer uuid>"}` -> 200 `{id,userId,state:"removal_recorded"}` after best-effort removal of observed sessions; 202 `removal_pending` after durable DB denial but uncertain provider completion; 400 malformed/self, 403 forbidden, 401 stale session, 503 unavailable. 200 is not proof no token can reconnect. Database command replay is idempotent while room active, not permission for arbitrary financial actions. Existing cleanup service RPC now excludes removed users. Existing list and join contracts unchanged except stricter session and expiry checks. Official LiveKit references for integration review: https://docs.livekit.io/reference/other/roomservice-api/ and https://docs.livekit.io/frontends/reference/tokens-grants/ ; real revocation semantics require approved sandbox verification.

Native replacement uses existing identity replacement response `{requestId,status,expiresAt,replayed}`. It verifies distinct UUID, known status, valid expiry and boolean replay, then checks account snapshot. Server policy, evidence and reviewer decisions remain the source of truth. Native memory-only session intentionally cannot restore after process death. No Android digital checkout change.

## Migration order

Exact base `db/production` highest observed 0022. Preserve all existing migrations. Cumulative proposed order: 0023_creator_text_posts.sql; 0024_identity_request_resubmission.sql; 0025_message_send_idempotency.sql; 0026_creator_broadcasts.sql; 0027_payout_dispatch_boundary.sql; 0028_creator_broadcast_removals.sql. 0028 depends on 0026 and existing profile, session, audit, affiliation and social contracts. 0027 requires full finance SQL chain. Full db/migrations dependency inventory and installed-schema reconciliation must be run in actual checkout. Never run against hosted Supabase. No SQL execution here. `db/tests/creator_broadcast_removals.sql` is transactional rollback test; `tasks/W03-broadcast-removal/test-concurrent-removal.sh` creates committed synthetic fixtures and enables broadcasts only in a fresh disposable loopback database, which must be destroyed afterwards. Do not tunnel to hosted or reuse a production database.

## Evidence and verification

- Exact-base Actions observed 11/11 jobs successful (baseline ONLY): https://github.com/worthkind/Student-creator-/actions/runs/46451535011 ; https://github.com/worthkind/Student-creator-/actions/runs/46451535023 ; https://github.com/worthkind/Student-creator-/actions/runs/46451535040. No new CI run.
- Final combined local Node 40/40 (text, identity, broadcast API and cleanup), payout 4/4 separately isolated. Total 44/44 targeted tests, zero failing. JVM 83 assertions, not 83 Android tests. Red/green logs: initial 5 new failures, payout 2, moderation 2, cleanup 1; native rotation reproduced failure, replacement initially lacked method. One moderation assertion required correcting wrong test actor; intermediate native compilation error in test setup corrected. Final rerun captured in `evidence/fourth-batch/exact-final-commands.log` including exact commands, counts, syntax checks and JVM compilation.
- Fourth patch covers 16 files, 420 insertions/18 deletions. Git diff inspected, whitespace checks passed, JSX syntax transpile no diagnostics (not actual Next build), changed MJS and shell syntax passed. Patch apply, strict whitespace apply, reverse apply check, all post-image hashes and byte-identical regenerated diff verified on reconstructed v3 fixture. Reverse restored baseline after clearing fixture-only intent-to-add index entries. Full checkout apply not established. Original three patch hashes verified, no full repository re-execution of old tests. Prior evidence logs retained unmodified. Git clone/network, PostgreSQL, application dependencies and Android SDK unavailable. No hosted, physical-device, live PSP, or actual LiveKit integration acceptance.

## Integration instructions for Codex

Extract outside the repository. Run `sha256sum -c SHA256SUMS` in bundle. Use actual local clean review checkout at exact starting SHA, not the fixture. If SHA differs, stop and reconcile manually without overwriting user work. Set `bundle` to the absolute extracted directory. Do not commit/push or trigger Actions. Inspect all four patches and original reports.

```bash
bash "$bundle/preflight-v2.sh" "$PWD"
git apply --whitespace=error-all "$bundle/worthkind-q1-q4-d362732-review.patch"
git apply --check "$bundle/followup-d362732.patch"
git apply --whitespace=error-all "$bundle/followup-d362732.patch"
(cd "$bundle" && sha256sum -c THIRD-BATCH.sha256)
git apply --check "$bundle/third-batch.patch"
git apply --whitespace=error-all "$bundle/third-batch.patch"
bash "$bundle/preflight-v4-after-v3.sh" "$PWD"
git apply --whitespace=error-all "$bundle/fourth-batch.patch"
git apply --reverse --check "$bundle/fourth-batch.patch"
while IFS= read -r line; do
  hash=${line%%  *}; file=${line#*  }
  [[ $(git hash-object -- "$file") == "$hash" ]] || exit 1
done < "$bundle/fourth-batch-result-blob-hashes.txt"
git diff --check
git status --short
node --test packages/content-core/test/creator-text-post-api.test.mjs packages/hosted-core/test/identity-resubmission-api.test.mjs packages/hosted-core/test/creator-broadcast-api.test.mjs packages/hosted-core/test/creator-broadcast-cleanup.test.mjs packages/hosted-core/test/payout-dispatch-boundary.test.mjs packages/hosted-core/test/payout-transfer-worker.test.mjs
bash scripts/test-android-catalog.sh
node --test scripts/migration-inventory.test.mjs
npm test
npm run build --prefix apps/web
```

Run prior reports' browser/SQL/worker checks, full disposable migration chain, inventory and role/RLS tests. On the fully migrated fresh local DB only, use `psql -X -v ON_ERROR_STOP=1 -f db/tests/creator_broadcast_removals.sql`; then with PGHOST=127.0.0.1, PGDATABASE=student_creators_test_<unique>, ALLOW_DISPOSABLE_DATABASE_TESTS=yes run `bash tasks/W03-broadcast-removal/test-concurrent-removal.sh`. Use local-only credentials configured outside code; never a hosted DSN. Destroy disposable DB. Integrate new DB contracts into local test manifest. No isolation loader for acceptance. Confirm no grant after removal, removal under concurrent join and stale provider token/reconnect behavior, retries after provider uncertainty, timeout and stale sessions. Verify actual Android internal build flag off/on, device test account replacement/rotation/background, no leaked ID/token, provider-approved synthetic acceptance only when separately authorized. Inspect exact final diff and untracked files, run secret scan, keep all hosted flags off. To roll back local code reverse patches in reverse order, preserve unrelated work; no hosted migration rollback.

## Still incomplete / external gates

Q1: full invite, independent evidence reviewer and supersession path, quarantine/scanner/processing/moderation, unified text/video creator discovery and cross-account playback/publishing acceptance. Q2: paid text integration, test checkout/webhook/ledger/refund/chargeback/bank authorization/settlement/concurrency full integration and policy approval. Q3: audience speaking/screen-share grants and revocation, community access, notifications, event and marketplace flows/moderation/expiry, complete social retry and block enforcement. No escrow. Q4: native video/upload recovery, authorized playback, social/live/community/marketplace/commerce parity, secure process-death persistence, weak network/accessibility, complete worker/scanner/observability, backup and restoration acceptance, release and security checks. Existing repo may contain portions; this review does not establish absence or completion of all features. These are outstanding verification or development work, not just integration debugging. No quarter accepted. Codex must reconcile and implement any genuinely missing features rather than assume a finished app. Production policy, live activation, infrastructure and deployment remain founder-gated.
