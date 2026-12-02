# Q1 creator-post integration — 2026-11-30

**State: implemented and locally tested; Q1 is not accepted.** This package is proposed for PR #94, not activated in the hosted database or deployed to Vercel.

## Roles and source

- Implementation/integration: reconcile existing creator-post work rather than rebuild it. Source commits `b86f46b`, `3d5d284`, `04eab22`, `b862d24`, `253d3fb` and `bb6e9a2` from the preserved `codex/creator-infrastructure` branch were integrated after review head `8ebb27810aa667f05b19cd2481f5cf6066d9605e`.
- Security review: independent read-only reviewer Wegener examined authorization, SQL installation, concurrency, UI state and API wiring. Ten findings were addressed in one correction pass. The reviewer did not subsequently approve the corrected tree; regression evidence below is the implementer's verification.
- QA: unit contracts, synthetic browser interactions, disposable PostgreSQL contracts/concurrency and isolated backup restores. No real identity evidence, users, money or provider traffic.
- Release/documentation: preserve no-deployment controls and the portable ChatGPT handoff. Resolve the actual PR head for publication SHA and CI; earlier checks do not certify this package.

## Implemented contracts

- General-interest text creation, published stories in the feed and public creator profiles, likes, comments and scoped report moderation. The existing video routes remain compatible. Photo creation and creator broadcasting are not represented as working features.
- Explicit browser transport operations use fixed paths and allowlisted fields. The server supplies the actor; caller-supplied ownership or moderation roles are not accepted.
- Creation retries retain their sender-scoped key after an uncertain response. Account changes remount drafts, personal posts and moderator state instead of retaining another account's data.
- Cursor validation preserves PostgreSQL timestamp precision and offsets. It rejects malformed calendar dates and unsupported precision instead of silently rounding pagination boundaries.
- Proposed `db/production/0023_creator_text_posts.sql` includes its own discovery/follow/message dependencies. It follows the existing identity `0021` and owner-status `0022`; the repository test rejects duplicate production migration versions.
- Original `social_discover` stays lesson-only. Trusted server activation selects the separate `social_discover_with_posts` before SQL limiting; the disabled feature cannot displace lessons or leak through alternate discovery reads. Recommendations for playback remain lesson-only. The public flag independently hides text cards and their controls; video metadata lookups exclude text IDs.
- Viewer/commenter blocks affect comment rows and counts. Dismissing one report leaves other reports open; hiding content resolves the relevant reports. Actor-wide quota locks precede per-post locks to serialize simultaneous actions across different posts.
- Text-only creators can be followed, contacted when their existing message preference permits it, and blocked without requiring a prior conversation. Existing session, eligibility, restriction and block checks remain.
- Both moderation queues initialize independently. Profile-prerequisite and disabled-provider responses give actionable errors without discarding drafts.

## Verification evidence

| Command / environment | Observed result |
|---|---|
| `npm test`, Node 22.23.1 | 619 passed, zero failed. |
| `APP_DATA_MODE=hosted npm run build --prefix apps/web`, creator-post flags enabled for synthetic testing | Passed; browser-secret boundary inspected 451 artifacts. |
| Same hosted build with both creator-post flags false | Passed; browser-secret boundary inspected 451 artifacts. |
| `PLAYWRIGHT_BASE_URL=http://localhost:3100 npx --no-install playwright test e2e/creator-posts.spec.mjs --workers=1 --reporter=line --timeout=60000`, from `apps/web`, enabled build | Five passed: error recovery, both moderator queues, uncertain-response retry, same-page account switching, story/reaction/comment transport. |
| `PLAYWRIGHT_BASE_URL=http://localhost:3100 npx --no-install playwright test e2e/hosted-frontend.spec.mjs --workers=1 --reporter=line --timeout=90000`, from `apps/web`, disabled-feature build and CI-equivalent synthetic test-checkout UI settings | Six passed, including hidden disabled-feature text, format filtering, communities, identity, checkout UI, account failures and responsive navigation. All API/browser fixtures intercept provider traffic; no checkout was initiated. |
| Disposable PostgreSQL workflow steps through identity concurrency, using native PostgreSQL 18.6 on a private Unix socket | Passed, including the exact proposed production artifact on both schema variants, legacy/new discovery, comment/report isolation and two simultaneous invited initializers. GitHub uses PostgreSQL 17 and must independently pass. |
| `bash tasks/W04-social/test-concurrent-creator-comment-quota.sh`, local `campus_ci` only | Passed: PostgreSQL observed the second transaction waiting for the actor advisory lock; exactly 20 comments remained across different posts. |
| Both disposable backup/restore contracts | Passed, including preserved financial gates, entitlements, journals and queue. This is not a hosted recovery drill. |

Unit/SQL/browser regressions were first observed failing for the missing transport, precision loss, account-state retention, blocked-comment visibility, independent moderation jobs, prerequisite errors and UI feature isolation, then passed after the corresponding fixes. An initial default-browser run lacked CI's runtime test-checkout UI flags; with the CI-equivalent synthetic settings, all six scenarios passed without changing checkout code. Do not equate intercepted browser fixtures with a hosted end-to-end flow.

## Publication and activation gates

- PR: https://github.com/worthkind/Student-creator-/pull/94 . Identity-workflow head `8ebb27810aa667f05b19cd2481f5cf6066d9605e` had all 11 checks pass. This package adds a dedicated enabled-feature browser job and an actor-wide quota test; its exact publication commit needs fresh complete CI.
- The CLI's workflow scope was insufficient; the existing, authorized GitHub connector successfully published the earlier identity workflow. Use its approved review-branch access without forcing refs or overwriting a moved head.
- Both production activation flags remain off. No hosted migration, Vercel deployment, main merge, real enrollment, live charge, refund or payout was performed.
- Before hosted activation, reconcile installed versions, source hashes, definitions, grants and dependencies in the existing Supabase project; obtain migration approval; install transactionally; verify actual owner/cross-account sessions and current-session revocation. The proposed artifact assumes the existing social/identity prerequisites and is not a standalone new database bootstrap.
- Q1 still needs the complete private identity and scanned-media/provider journey, scanner capacity/access, hosted two-account evidence, verified email sending domain and broader accessibility/device acceptance. Keys in Vercel are configuration, not runtime acceptance. Q2–Q4 remain sequentially gated by full quarter acceptance.

## Rollback / forward repair

Before activation, retain false server/public flags and revert the review package if required. No hosted rollback is currently needed because no hosted schema changed. After any separately approved install, prefer disabling the feature and a reviewed forward migration; do not drop posts, evidence or financial data to roll back code. Preserve both the source branch and published integration for audit/recovery. Keep the credential-free continuation handoff current.
