# Fifth cumulative implementation batch — Worthkind Student Creators

## Provenance and scope

Repository worthkind/Student-creator-, PR #94, authorized branch codex/q1-creator-journey. Starting repository commit d3627327c31d442a1294e89b92c24812022d4c58 (observed PR head and 11 successful CI jobs during V4 work; no CI claim for this patch). V4 recovered from its actual archive; its manifest verified before adding this batch. Git clone/full checkout unavailable. Local fixture commit is not the GitHub commit. Exact source recovery of the two LiveKit provider files checked against original Git blobs 602cea951139998ed722e52167a65dfc174f7139 (room service) and 9583a94c962c6146abf78ae7dcf5cf0d22ce8394 (tokens). Applied corresponding existing followup patch to recover provider postimages. All earlier patch files remain unchanged. No remote writes, no credentials, no hosted migrations, no live financial or enrollment operations. Existing flags remain off.

## Changes and contracts

Q1: text review queue re-read after reviewer authorization, matching current projection and re-confirmed session/capability. Strict string UUID validation instead of coercion. A stale moderation row cannot be released from the initial queue read. Two new regressions failed before and passed after correction. This is not an assertion of full creator publishing acceptance.

Q2: retained earlier financial dispatch boundaries; four targeted isolated payout tests rerun. No new payment policy or feature invented. Full financial workflow remains incomplete/unverified.

Q3: existing POST /api/broadcasts, exact allowed Origin, current JWT and active student session. New action {action:"permissions",id:<broadcast UUID>,userId:<viewer UUID>,mode:"listen"|"speak"|"share"|"speak_share"}. Host only, excludes self, removed/ineligible viewers cannot receive privileges, schema authorization rechecks host and activation. 202 {id,userId,mode,state:"permission_pending"} means durable requested mode, not provider confirmation. Existing participants action returns {userId,mode}, with unconfirmed for missing/inconsistent provider permissions. Roster mode is observed provider state, not guarantee of current durable intent. Native/web joins remain subscribe-only for viewers; final durable grant rechecked after signing so removal during issuance does not release token. There is still a race after the final check and before client/provider use.

Migration 0029 extends the existing private broadcast schema with a unique per-broadcast/per-user permissions row, RLS, revoked direct grants, idempotent changes under room row lock and audit event. Public command wrapper delegates existing commands unchanged. New read_creator_broadcast_audience_permissions(_id uuid,_lease uuid,_identities text[]) is service-only, requires exact current reconcile lease with >10 seconds remaining, and reuses existing participant authorizer. Returns only authorized identities with role and desired mode. Preserve 0023–0028 and all installed migrations; 0029 follows 0028. No new hosted enablement. SQL contract and concurrent identical request tests provided but NOT executed. Full SQL dependency and privilege acceptance required.

Existing reconciliation worker applies approved audience grants through LiveKit Twirp UpdateParticipant; provider room and participant identity and returned permission must match. Microphone and screen video only; no audience camera, data publishing or metadata updates. Requires active authorized host with media. Downgrades, excessive/malformed privileges and unauthorized participants trigger disconnection and revocation; a viewer may reconnect with subscribe-only grant if still allowed. Upgrades recheck desired permissions after provider response; stale or uncertain grant triggers compensating removal and retry. Permission changes bounded to ten per reconcile lease; host mode stored per user (all authorized sessions of that user) and latest committed host mode wins; maximum 500 stored audience rows per broadcast. Those are engineering decisions, not founder policy. Provider/DB are not one transaction, and compensation can fail; previously issued/refreshed provider credentials and outages can delay revocation. No guaranteed latency. Permission table must exist before enabling worker/feature. Test-only provider responses do not establish actual LiveKit revocation semantics. References: https://docs.livekit.io/reference/other/roomservice-api/ ; https://docs.livekit.io/frontends/reference/tokens-grants/ ; https://docs.livekit.io/intro/basics/rooms-participants-tracks/participants/ .

Web workspace adds explicit host permission controls, observed permission status, and viewer-initiated microphone/screen share controls. Permission update events stop capture or disconnect on uncertain state. No automatic recording/publishing on grant. Actual client SDK compatibility, browser permissions and cross-session behavior need full acceptance.

Q4: native authenticated read-only broadcast discovery via existing POST /api/broadcasts {action:"list"}. Strict projection, stale account generation protection, clears on background or expiry/30-second snapshot lifetime. No native playback/join SDK supplied; UI explicitly states native playback unavailable. No Android checkout change. Native transport/client compiled on JVM, Activity not compiled. Process-death session recovery and rest of native parity remain open.

## Actual tests and evidence

New patch: 18 files, 463 insertions, 25 deletions. Final directly executable Node suite 57/57 passed, plus 4/4 isolated payout tests = 61/61 targeted tests, 0 failures. Isolation loader used only for payout boundary test because base configuration modules are absent from partial fixture; never use for integrated acceptance. 91 Java assertions passed, not 91 Android instrumentation tests. Node syntax, JSX syntax transpile (0 diagnostics), shell syntax and Git whitespace checks passed. Red/green logs for provider modes, reconcile, text, strict broadcast ID, join-removal race and native discovery preserved in evidence/fifth-batch/. Exact commands for final runs in final-node.log, final-java.log, final-static.log. Patch digest, 14 exact v4 preimages, 4 new paths, and all 18 result blobs recorded. Strict apply, result hash verification, reverse apply and clean restoration verified on reconstructed v4 fixture; full repository apply not proven. See patch-verification.log and v4-archive.log. Earlier evidence unchanged, not rerun wholesale. PostgreSQL, Android SDK, full app dependencies and live provider acceptance unavailable. No new CI triggered.

## Local Codex integration

Extract outside checkout. Verify `sha256sum -c SHA256SUMS`. Follow FOURTH-BATCH-REVIEW.md integration through fourth patch, with actual repository HEAD exactly d3627327c31d442a1294e89b92c24812022d4c58, no intermediate commit. Preserve work and reconcile any mismatch instead of forcing patches. Before running full application acceptance, apply fifth:

```bash
bash "$bundle/preflight-v5-after-v4.sh" "$PWD"
git apply --whitespace=error-all "$bundle/fifth-batch.patch"
git apply --reverse --check "$bundle/fifth-batch.patch"
while IFS= read -r line; do
  h=${line%%  *}; p=${line#*  }
  [[ $(git hash-object -- "$p") == "$h" ]] || exit 1
done < "$bundle/fifth-batch-result-blob-hashes.txt"
git diff --check
node --test packages/content-core/test/creator-text-post-api.test.mjs packages/hosted-core/test/identity-resubmission-api.test.mjs packages/hosted-core/test/creator-broadcast-api.test.mjs packages/hosted-core/test/creator-broadcast-cleanup.test.mjs packages/livekit-provider/test/livekit-broadcast-adapter.test.mjs packages/hosted-core/test/payout-dispatch-boundary.test.mjs packages/hosted-core/test/payout-transfer-worker.test.mjs
bash scripts/test-android-catalog.sh
node --test scripts/migration-inventory.test.mjs
npm test
npm run build --prefix apps/web
```

Run previous SQL/browser/worker tests and native internal build. Inventory installed base definitions and unique versions without applying anything hosted. Apply chain 0023–0029 only in disposable local DB after dependencies; run all earlier SQL tests plus `psql -X -v ON_ERROR_STOP=1 -f db/tests/creator_broadcast_audience_permissions.sql`. For the concurrent test use PGHOST=127.0.0.1, PGDATABASE=student_creators_test_<unique>, ALLOW_DISPOSABLE_DATABASE_TESTS=yes and `bash tasks/W03-broadcast-permissions/test-concurrent-permissions.sh`; direct local disposable database only, no tunnel or hosted credentials. Destroy test DB. Integrate contracts into local test runner. Confirm RLS/direct grants, denial and replay, concurrent grant/revoke/removal and worker lease expiry, provider timeout/partial ack, actual cross-session reconnect and track revocation; validate browser/Android behavior using synthetic approved test environments only. Never initiate real payments or enable production flags. Roll back local code in reverse patch order, not hosted SQL. If exact base has moved, reconcile before apply. No push or Actions.

## Remaining work (not accepted)

Q1 complete onboarding/evidence/media/scanner and playback acceptance, wider creator discovery and moderation. Q2 paid text and full test checkout, ledger, reversal, payout and reconciliation integration. Q3 complete community and notification controls, events and physical goods marketplace with moderation, expiry and separate commerce; provider-confirmed live permissions/revocation acceptance remains outstanding. Q4 native media SDK, upload and playback, secure process-death recovery, messaging, communities, marketplace, finance parity and weak-network/accessibility acceptance; worker reliability/scanner, backup/restore, observability, release and security acceptance. Some implementations may exist in uninspected base files. Do not infer absence/completion from this partial reconstruction. No quarter fully accepted. Full-checkout integration is necessary; outstanding independent development is not disguised as acceptance testing.
