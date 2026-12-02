# Worthkind Student Creators — cumulative Q1–Q4 review handoff

## Repository and authorization

Repository: https://github.com/worthkind/Student-creator-

PR #94 (draft), branch `codex/q1-creator-journey`.

Exact base SHA and last observed remote head: `d3627327c31d442a1294e89b92c24812022d4c58`.

The founder extended the previous Q1-only scope to repository work across all four quarters, but wants to conserve GitHub Actions credits and have Codex review locally. **Do not push, open a new PR, trigger Actions, merge, deploy, activate a feature, apply a hosted migration, make live provider calls, or spend money.** No such action was taken while preparing this package. Preserve PRs #91–93 and all existing branches. No real students, credentials or financial records were used. The previous Q1 patch is incorporated; do not apply it separately.

## Patch and integrity

`worthkind-q1-q4-d362732-review.patch`

SHA-256: `27f21e798cfdfcdb533fab70aa003490a8a34d6bf243bc238f237be0493eb3b6`

39 files changed, 1,316 insertions, 21 deletions. No new remote commit. This is a proposed implementation, not a release or completed quarter.

`preflight.sh` is a read-only verifier: checks exact base commit, clean checkout, digest, all 17 modified pre-existing file blobs and `git apply --check` against the actual checkout. It does not reset, write, install or push. If the head differs, manually reconcile rather than overwrite. This is especially important because seven files were reviewed via exact source excerpts instead of a full local file copy.

## Q1 — creator publishing, identity, and media

- Course-independent original text posts; ownership, rights attestation, explicit visibility/category, versioned edit and submit, scoped independent approval/rejection, no self-review, actor-scoped idempotency, take-down history, discovery/search and creator portfolio. Public guests see title/alias metadata only for public posts; full text requires eligible student access. New text-only creator public-profile visibility policy, respecting student restrictions and published content. Existing video/course models remain intact. Existing creator directory behavior and follow/profile compatibility must still be validated against the full schema.
- Reuse one immutable upload per identity request: resubmission creates a new linked request; preserve old files, decisions and audit history. The old pending request becomes revoked. Restrict replacement to eligible unverified applicants with approved policy; no auto-verification; bounded replacements; replay returns current successor. Reviewers use both exact request and upload IDs and independent capability checks. Owner can request a replacement in verification UI; scoped reviewer queue and bounded attachment download; approval requires clean evidence and the existing approved manual verification policy. Existing approved-grant renewal, retention and legacy reviewer path compatibility need review.
- Media session/eligibility recheck before returning signed upload or ready media responses and before media writes. Provider/scanner/storage failure tests verify no unsafe dispatch and fail-closed behavior. Hosted acceptance remains outstanding.

## Q2 — creator monetization

- Extend existing checkout bridge, not a new payment system. Recheck account after reservation and before returning checkout details; do not initialize a provider payment when the session has been revoked. Fresh reservations that cannot proceed remain subject to durable reconciliation rather than pretending success. Verify test settlement references, amount, currency, fees and transaction ID independently before settling.
- Update existing synthetic settlement fixture with its actual reference. Six new payment regression cases pass in isolation (two passed before correction; four failed). No Paystack request or actual payment, refund or payout occurred. Fee split, ledger, withdrawals, refund rules and full provider reconciliation require further testing and founder decisions. Paid text-post checkout was not added.

## Q3 — social and campus

- Preserve current messaging model, authorization, preferences, blocks, rate rules and pair lock. Add default-disabled sender-scoped message retry receipts and keyed RPC; message and receipt written in the same database transaction. Exact retry returns same message; altered recipient/body conflicts. Revoked sessions cannot replay. Existing unkeyed client remains compatible until gated keyed UI is selected. Browser keeps a stable request key for mounted retries, clearing on edit or confirmed success.
- SQL contract test and web-client/API test additions are written, not run here. Existing full source integration must be verified by Codex. Persistent retry keys across process death, actual creator LiveKit broadcasts, communities/events/marketplace completion and provider acceptance remain outstanding; do not present class sessions as creator broadcasts.

## Q4 — Android and release

- Existing native private-response boundary checks the current remote session again after the network read; changed owner, revocation, expired or unavailable verification cannot release private data. Still checks local generation and expiry. Existing JVM test updated and six new regression cases added. 29 existing checks and 6 new cases pass. This is a JVM boundary improvement, not a completed native sign-in, upload, social, commerce or live app.
- Android currently has a public catalog baseline. Full native parity, Gradle/physical device testing, accessibility, offline/recovery, observability, operational runbooks, backup/restore and worker capacity acceptance remain outstanding.

## Activation and migration ordering

New additive migrations, strictly after the actual existing migration chain:

1. `db/production/0023_creator_text_posts.sql`
2. `db/production/0024_identity_request_resubmission.sql`
3. `db/production/0025_message_send_idempotency.sql`

All three SQL feature policies are initialized disabled. App flags are also off unless explicitly set. Text posts require `STUDENT_CREATORS_TEXT_POSTS_ENABLED` and `STUDENT_CREATORS_TEXT_POSTS_SCHEMA_READY`; identity replacement requires `STUDENT_CREATORS_IDENTITY_RESUBMISSION_ENABLED`, `STUDENT_CREATORS_IDENTITY_STATUS_ENABLED` and `STUDENT_CREATORS_IDENTITY_DATA_POLICY_APPROVED`; keyed message UI requires `STUDENT_CREATORS_MESSAGE_IDEMPOTENCY_ENABLED`. Do not turn them on in hosted environments. Test fixtures may enable only inside isolated disposable databases. Review migrations, grants, policy dependencies, transaction locks, replays, audit/retention and compatibility before any release approval. Existing migrations 0021 and 0022 unchanged.

The existing manual verification and scoped governance SQL must already be installed before 0024. The disposable harness uses a minimal dependency chain, not the entire production migration history. Full installed-schema reconciliation and migration inventory remain mandatory.

## What actually ran

Starting-commit prior Codex report: 615/615 repository tests, production build and browser-secret scan (437 artifacts), 11/11 existing exact-head CI jobs. This is baseline evidence only, not evidence for the new patch.

In this environment, Node 22.16.0 and javac 21.0.12.1 were available. Final isolated Node run: **37/37 passed**, comprised of 12 text API, 7 media, 6 payment, 8 identity and 4 bounded attachment download tests. Missing transitive dependencies were explicitly isolated by loaders that throw if an unavailable adapter is invoked. Tests use synthetic injected boundaries, not live provider transactions. New Android JVM cases: **6/6**, plus **29** original checks. Regression evidence: payment before 2/6; Android response recheck before 1/6. Full logs included in `evidence/`.

13 complete JS/MJS changed files passed `node --check`. Nine complete JSX changed files passed TypeScript syntax transpilation diagnostics; not a Next.js build. Bash syntax passed. `git diff --check` passed on complete-source fixture changes. Cumulative forward application, apply, and reverse check passed against reconstructed fixture (32 full-source changes plus seven excerpt-based changes); not a full repository clone. No direct GitHub clone, PostgreSQL, Docker, Gradle or full application dependencies available here. No claim of full end-to-end, SQL, Playwright, Android build, actual provider, or new exact-head CI acceptance.

## Local review commands (no credit-consuming CI)

From a clean full clone on the exact base, set `bundle` to the absolute extracted bundle directory. Inspect patch first. Run:

```bash
bash "$bundle/preflight.sh" "$PWD"
git apply --whitespace=error-all "$bundle/worthkind-q1-q4-d362732-review.patch"
git diff --check
git apply --reverse --check "$bundle/worthkind-q1-q4-d362732-review.patch"
node --test packages/content-core/test/creator-text-post-api.test.mjs \
 packages/hosted-core/test/live-media-session-boundary.test.mjs \
 packages/hosted-core/test/hosted-paystack-session-boundary.test.mjs \
 packages/hosted-core/test/hosted-paystack-bridge.test.mjs \
 packages/hosted-core/test/identity-resubmission-api.test.mjs \
 packages/hosted-core/test/hosted-social-api.test.mjs \
 apps/web/lib/hosted-creator-client.test.mjs \
 apps/web/lib/identity-review-download.test.mjs
node --test scripts/migration-inventory.test.mjs
bash tasks/W01-creator-text-posts/test-text-posts.sh
npm test
npm run build --prefix apps/web
```

Use repository-approved local test configuration only. The disposable SQL script refuses remote Docker contexts, does not pull images, uses a network-isolated local `postgres:17-alpine` container, and removes that container on exit. It requires the image already available; do not use hosted URLs as fallback. Run the complete existing disposable PostgreSQL contract suite separately. Run `apps/web/e2e/creator-text-posts.spec.mjs` in the existing isolated Playwright configuration, using test flags and synthetic API fixtures. Add/run identity review and keyed messaging browser acceptance after inspecting the actual UI and SQL contracts.

JVM boundary checks, without a Gradle build:

```bash
jvmout=$(mktemp -d)
javac -d "$jvmout" \
 apps/android/app/src/main/java/org/worthkind/studentcreators/MobileSessionBoundary.java \
 apps/android/tests/MobileSessionBoundaryTest.java \
 apps/android/tests/MobileSessionResponseRecheckTest.java
java -cp "$jvmout" org.worthkind.studentcreators.MobileSessionBoundaryTest
java -cp "$jvmout" org.worthkind.studentcreators.MobileSessionResponseRecheckTest
rm -rf "$jvmout"
```

If new tests are not included by the default `npm test` glob, wire them into the local test manifest without triggering CI. Inspect the existing Android test runner and add the new JVM class there. Run actual Android build/acceptance locally with approved SDK; no Play upload. Do not use the isolation loaders for final integration acceptance. They are supplied solely to reproduce the limited work done in this environment.

## Review and remaining work

First review the cumulative patch in the real checkout, especially three migrations and current-schema dependencies. Fix issues before moving forward. Check all acceptance criteria in `docs/execution/QUARTERLY_DELIVERY_AND_INTEGRATION_CONTRACT.md`; continue with genuine missing functionality across Q1–Q4, not arbitrary percentages. Prioritize complete creator publish and replacement/review journeys, two-account hosted acceptance only when separately approved, payment/ledger/refund/withdrawal accounting integrity, real creator broadcast lifecycle, and full native parity. Keep every live operation gated. Do not recreate existing working features unnecessarily. The patch deliberately does not activate or invent external systems.

Report exactly what was locally verified, integrated, unverified and blocked. Keep a local review branch/worktree and consolidate fixes. **No push until the founder separately approves spending CI credits.**
