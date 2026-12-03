# Continuation batch 3 — native text publishing and viewer eligibility

This is an incremental patch after BOTH patches in v2. Repository worthkind/Student-creator-, draft PR #94, branch codex/q1-creator-journey. Exact remote base reconfirmed d3627327c31d442a1294e89b92c24812022d4c58. No remote commit, Actions run, deployment, hosted migration, real student enrollment, provider action, financial operation or secret change. Keep all work local. No previous patch is superseded in isolation.

## Implemented in this patch
- Native text post transport uses the fixed existing /api/creator-posts route with current bearer, no cookie, bounded JSON and no redirects. The session client discards stale/401 responses. No new credential or provider.
- NativeTextPostPanel is integrated into NativeAccountActivity for eligible students. Search/discovery, own text posts, create/edit drafts, rights and visibility selection, submit and remove use the same server contract as web. No automatic publication; independent moderation remains server-owned. Exact mutation bytes (including key and version) retained in memory for explicit retry after uncertainty; cleared on account change, logout or destruction. Private UI fields cleared on background. Process-death retry recovery not implemented. Existing server feature flags still apply; the existing nativeAccountEnabled build flag must be on to expose the account screen.
- Signed text discovery revalidates current student eligibility through the existing requireStudent auth adapter before releasing full text. Foreign identity, revoked eligibility and provider failure fail closed. This is not atomic with external reads and does not independently reconfirm every content/block change at release.

## Changed files
- apps/android/app/src/main/java/org/worthkind/studentcreators/NativeAccountActivity.java
- apps/android/app/src/main/java/org/worthkind/studentcreators/NativeAccountClient.java
- apps/android/app/src/main/java/org/worthkind/studentcreators/NativeAccountTransport.java
- apps/android/app/src/main/java/org/worthkind/studentcreators/NativeTextPostPanel.java (new)
- apps/android/tests/NativeAccountClientTest.java
- apps/web/app/api/creator-posts/route.js
- packages/content-core/src/creator-text-post-api.mjs
- packages/content-core/test/creator-text-post-api.test.mjs

No new migration. Preserve 0023–0027 proposed order. The previous two patches are unchanged.

## Local evidence
- Node v22.16.0: `node --test packages/content-core/test/creator-text-post-api.test.mjs`: previous 12/12; new eligibility regression 12/13 (200 instead of 403); corrected final 14/14, including foreign/error denial. Exact prior API, test and bounded-response files reconstructed from the review package/source fixture. Synthetic network only.
- Java `javac --release 17 -d <temp> apps/android/app/src/main/java/org/worthkind/studentcreators/NativeAccountTransport.java apps/android/app/src/main/java/org/worthkind/studentcreators/NativeAccountClient.java apps/android/tests/NativeAccountClientTest.java`; `java -cp <temp> org.worthkind.studentcreators.NativeAccountClientTest`: pre-change new route regression stopped with NoSuchMethodException; final 69 assertions passed (previous 58). This is JVM transport/session coverage only, not an Android Activity compile or device test.
- `git diff --check`, `git apply --check`, apply with whitespace=error-all, reverse apply check passed on exact preceding patch file fixture. Not a complete checkout. Digest in THIRD-BATCH.sha256. No full npm/Next/Gradle/PostgreSQL run possible in this environment. Native panel and integration code require Android SDK compilation and UI acceptance. The previous batch tests are not all re-run by this incremental check.

## Review order
On the actual clean checkout at the exact remote base, run preflight-v2.sh and apply both original patches in their documented order. Then from repository root:

```bash
(cd "$bundle" && sha256sum -c THIRD-BATCH.sha256)
git apply --check "$bundle/third-batch.patch"
git apply --whitespace=error-all "$bundle/third-batch.patch"
git apply --reverse --check "$bundle/third-batch.patch"
git diff --check
node --test packages/content-core/test/creator-text-post-api.test.mjs
bash scripts/test-android-catalog.sh
npm test
npm run build --prefix apps/web
```

Run the earlier disposable DB, browser, build, security and migration inventory tests; use native account-enabled internal build and synthetic hosted endpoints to exercise text post flows. Do not push, deploy, apply hosted migrations or activate financial services. To revert this incremental patch locally, reverse it before reversing the other two.

## Remaining
Paid text entitlement accounting, general native video upload/playback and social/live/purchase parity, campus event and marketplace workflows, host-controlled audience speak/share, policy-bound finance reconciliation and provider/physical-device acceptance are still incomplete. This is not an accepted Q1–Q4 release. Full-checkout verification is the first integration prerequisite. No new public activation flags or pricing decisions were introduced.
