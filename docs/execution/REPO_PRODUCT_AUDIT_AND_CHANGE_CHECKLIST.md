# Student Creators — Repository Audit and Change Checklist

**Reviewed:** 2026-11-29  
**Repository:** `worthkind/Student-creator-`  
**Local checkout:** `codex/week1-identity-foundations` at `4656f05cca60f62d32287b69e955c72afd4f91c5`; based on `main` `1f3a9e9bd4d5ab333921fa5940d55f0dff9fc48d`.  
**Purpose:** distinguish existing implementation from corrections, unfinished work, and real acceptance gates. This is a source/PR audit, not a claim that the product is release-ready.

## Status key

- **Present** — relevant source/tests exist in the audited local checkout or identified PR. Does not imply hosted acceptance.
- **Partial / verify** — implementation exists, but a meaningful integration, safety case, policy, or acceptance step remains.
- **To implement** — no complete usable implementation or proof was found for the requested outcome.
- **External gate** — requires owner/provider/device/operations evidence; code alone cannot satisfy it.

## Product direction to preserve

- Student Creators is a creator-first social platform for students—not an LMS and not restricted to classroom content. Students can post learning, skills, AI, business, creative work, campus life, event flyers, and other lawful, policy-compliant interests.
- One account can watch, create, build a portfolio, follow/interact, join communities, message, attend classes, and earn when the relevant safety and commerce gates are satisfied.
- Public creator identity is separate from private legal/student verification. Only eligible, verified students publish under the current policy; moderation, rights, blocks, and account sanctions remain server-enforced.
- The founder wants a percentage-based platform/creator share and would like very fast withdrawals. The exact commission, who bears processing fees, settlement availability, refund/chargeback treatment, reserves, minimums, and payout timing are **not yet approved business rules**. Do not promise instant withdrawals or calculate production earnings from an assumed percentage.
- Keep the existing Next.js/Node modular monolith and adapters. The requested “plugin infrastructure” means replaceable provider/feature boundaries inside the app—not a ChatGPT plugin and not a requirement to split into microservices.
- Preserve the existing Supabase project and working app. Do not deploy to Vercel, apply hosted migrations, enable live money, or enroll real students as part of this audit.

## What is already in the repository

### Web product and local behavior

- **Present:** responsive web app routes for feed, For You/Following, Shorts, search, sign-in/join/recovery, creator profiles/studio, content/watch pages, saved posts, purchases, communities, messages, notifications, classes, account security, and governance/manage.
- **Present:** local-core workflows/tests for account/session, student verification, content drafts and review, profiles, follows, likes, comments/reports, bookmarks, creator restrictions, messaging, communities, and study sessions.
- **Present:** protected local media and synthetic commerce foundations, including paid access tests, order/replay/reversal cases, purchase history and creator earnings primitives. These are not proof of hosted PSP checkout, hosted entitlements, or withdrawable cash.
- **Partial / verify:** the user’s wider content scope must be represented consistently throughout creator creation, discovery, moderation, and community UX—not just course/category-oriented content. Existing product scope and current web/short-form screens need a parity review against the broad student social network intent.
- **Partial / verify:** Brilliant screenshots are visual references only. Complete screen-by-screen responsive and accessible UX for all existing journeys; do not substitute static mock screens for working features.

### Hosted backend and provider integrations

- **Present:** hosted-core includes route/runtime pieces for account lifecycle, identity evidence, discovery/social, Mux media/playback/webhooks, Paystack/payment workflows, LiveKit classes, notifications, payouts, governance, and health/worker operations. Most routes have focused automated tests.
- **Present:** production and draft SQL, RLS/security contracts, isolated database tests, and migration inventory scripts exist. The SQL in the repository is not proof it is installed or safe on the connected hosted project.
- **Partial / verify:** current branch's unsaved local edits add provider readiness reporting and duplicate production migration detection. `npm test` passed **603/603** on this checkout on 2026-11-29. Build and remote exact-head CI have not been run for this working diff.
- **External gate:** the read-only Supabase checkpoint reports 50 migrations, 67 public tables with RLS enabled, private identity/media buckets, and no installed invited-identity onboarding policy. Hosted Auth, authorized object operations, two-account isolation, migration checksum equivalence, and real hosted journeys remain unverified. See `HOSTED_SUPABASE_READ_ONLY_CHECKPOINT_2026-11-29.md`.
- **External gate:** Vercel environment metadata was inspected without reading secret values. LiveKit API secret is missing; Paystack test mode is disabled; Mux credential-role mapping is unresolved. Do not guess at secrets or claim connected provider functionality from variable names.
- **External gate:** no worker VM host/SSH access has been established; the reported 1 GB instance is not accepted for ClamAV worker readiness. Worker PR #91 is a separate candidate and needs integration/review plus suitable capacity.

### Native Android

- **Present:** a native Android catalog app and memory-only session boundary are in the local repository.
- **Candidate in open PR #93 / local infrastructure branch:** hosted native sign-in, refresh/logout, and encrypted refresh-token storage with JVM tests. Review as a discrete slice; it is not in the audited current branch and does not establish real-device keystore or hosted-auth acceptance.
- **To implement / verify:** native creator, upload/recovery, authorized video playback, social/community/message, class participation, purchases/earnings, and accessible low-bandwidth workflows. Keep native digital checkout disabled pending Google Play policy review.
- **External gate:** Android build/device, lifecycle/process-death, accessibility, and weak-network acceptance have not been demonstrated for the full product.

## Change list — in dependency order

### A. Reconcile existing work before adding duplicates

- [ ] Refresh canonical `main`, all open PR heads, issue requirements, and exact-head checks before integration.
- [ ] Review **PR #93, “Establish modular infrastructure boundaries”**: current GitHub state is open, clean, with reported checks successful. It injects hosted auth at the web route composition edge; moves LiveKit token/room code behind a provider boundary while preserving local-core compatibility; extracts bounded HTTP-response handling into platform-core; adds import-boundary tests and updates the architecture contract. This directly matches the requested integration/plugin-style architecture. Do not describe it as merged/shipped until it is.
- [ ] Review **PR #92, “Full-height Shorts with overlaid social controls”**: open and reported checks successful; preserve its concurrent Shorts work and reconcile with current feed/creator UI rather than overwriting it.
- [ ] Review **PR #91, worker readiness**: open and reported checks successful; it changes explicit hosted readiness to require a healthy worker tick. Treat this as readiness signaling, not proof that a production worker is deployed or correctly sized.
- [ ] Audit the many older draft PRs (including #32, #42, #44–#79): GitHub currently reports many as dirty and/or with failed checks. Cherry-pick only reviewed, still-needed behavior; do not merge a stack of stale branches wholesale.
- [x] Resolve the repository production migration collision: creator text posts use `0023_creator_text_posts.sql` after invited identity `0021` and owner status `0022`, with a uniqueness regression and disposable installation tests. See `Q1_CREATOR_POST_INTEGRATION_2026-11-30.md`.
- [ ] Separately reconcile those source versions/hashes/definitions/grants against installed Supabase migrations before any hosted installation. Repository uniqueness does not establish installed equivalence.

### B. Complete Week 1 foundation (first release gate)

- [ ] Integrate and verify identity/auth boundaries: invite-bound account initialization, current-session checks, private evidence, human scoped reviewers, expiry/revalidation, appeal and deletion/retention outcomes.
- [ ] Fix the deployment-mode ambiguity: a `staging` label pointing to the existing project is not isolated staging. Obtain founder-approved isolation strategy while preserving the existing production project and do not create a new DB without authorization.
- [ ] Produce a migration manifest with source path, version, hash, dependencies, grants, observed installed version, and intentional deviations. The current inventory can hash repository files; hosted history does not prove installed source hashes.
- [ ] Verify private identity/media storage through actual authorized routes and two distinct synthetic accounts. Test owner/reviewer access, anonymous denial, cross-account denial, exact cleanup, and revocation.
- [ ] Finish media upload lifecycle: owner reservation, quarantine, exact-byte scan, Mux dispatch, webhook signature/idempotency, retry/reconciliation, processing/moderation/publication, authorized short-lived signed playback, renewal without playhead loss, captions, and data-saving behavior.
- [ ] Finish notification/recovery delivery evidence and LiveKit role-scoped token lifecycle; students enter subscribe-only and request host permission to speak/share. Revocation must end existing participation, not just future grants.
- [ ] Run worker Node 22 + ClamAV on approved adequate existing capacity with durable leases, scanner freshness, separate liveness/readiness, redacted alerts, and an operational runbook. No VM deployment until the founder supplies usable access and capacity.
- [ ] Keep all enrollment, public registration, real payments, payouts, and release approval disabled until every relevant gate has evidence.

### C. Complete the creator-first product flows (after foundation)

- [ ] Make broad student content types/topics first-class across post composition, interests, search/discovery, feeds, profile portfolio, sharing, and moderation (not course-only cards).
- [ ] Complete robust social rules across feed/profile/community/comments/DMs/notifications: visibility, private membership, creator blocks, account sanctions, cross-account isolation, pagination, sender-scoped idempotency, replay and rate limits.
- [ ] Complete web creator journey from draft/rights metadata through interrupted upload recovery, review, publish, public preview, signed playback, captions, and removal/revocation.
- [ ] Complete portfolio and community/class journeys with the existing moderated host-controlled participation policy. Assignments remain a linked community/class feature, not a reason to turn the product into an LMS; do not implement a full assignment service unless separately approved.
- [ ] Deliver native Android parity for account, discovery, studio, profile, social, media, community, class, and creator-earnings views. Every call uses the shared backend permission model and secure native session lifecycle.
- [ ] Complete accessibility and low-bandwidth design across light/dark modes, large text, assistive tech, keyboard, captions, data-saving controls, offline/error/empty/loading states, interrupted operations, and Android process recovery.

### D. Finish commerce and money policy without live financial actions

- [ ] Reconcile isolated test accounting with the installed live-only order constraint and disabled legacy test gate. Do not re-enable the old test checkout by changing a flag alone.
- [ ] Verify Paystack test initialization, exact server-locked amount/currency/reference/buyer, provider lookup, durable webhook inbox, idempotent entitlement, replay/concurrency, uncertain outcomes, refund/chargeback workflow, and balanced ledger using synthetic/test-mode data only.
- [ ] Agree founder policies before presenting real earnings: commission percentage, fee bearer, refunds/chargebacks, class cancellation/no-show, access duration, creator eligibility, payout reservation, minimums/cadence, instant-withdrawal feasibility, and graduation treatment.
- [ ] Treat “withdraw ₦200 immediately” as an aspiration, not an implemented or guaranteed payment. Validate PSP settlement/transfer timing and fees, account verification/KYC, risk holds, and available balance before UX or marketing promises.
- [ ] Keep payouts/withdrawals and real charges/refunds disabled in tests. Native digital goods checkout remains gated by Google Play policy.

### E. Release acceptance and operation

- [ ] Run unit, module-boundary, security, SQL/RLS, production build, web browser, Android build/instrumentation, accessibility, and exact-final-SHA CI.
- [ ] Run actual hosted acceptance for provider-dependent paths (Supabase Auth/storage, Mux signed upload/playback, Paystack test checkout, LiveKit moderated room, Resend delivery, worker scan) with synthetic accounts and no live financial operation.
- [ ] Complete logs/metrics/alerts, incident response, secrets rotation, deployment/rollback, and authorized isolated restore rehearsal. Redact identity, message, payment, and secret data.
- [ ] Complete single-consenting-student real-device acceptance first; founder approves any enrollment expansion and live financial activation.
- [ ] Do not deploy to Vercel in this work. Avoid any workflow or action that triggers deployment until the founder separately authorizes it.

## Current open PR snapshot

GitHub CLI was queried on 2026-11-29. PRs #91, #92, and #93 are open, non-draft, `CLEAN`, and their reported checks have no failed/pending result in the snapshot. Several older draft PRs are dirty or have failures; those checks are historical branch evidence, not main or current-checkout acceptance. Existing PR check summaries include Vercel statuses; this audit did not trigger them, push a branch, or request a deployment.

## Evidence and next step

- The 603 passing tests demonstrate this local branch's automated unit/contract coverage only. They do not demonstrate a complete app, browser/device acceptance, provider validity, hosted Supabase behavior, or deploy readiness.
- Preserve the current uncommitted provider/migration safeguards; review them as code before committing. No product source was changed to create this audit.
- First engineering integration target: review PR #93's narrow architecture diff, reconcile it with the Week 1 branch and migration naming, then run the full local test/build suite on the exact integrated commit. Continue with PR #91 and #92 as independent, separately verified slices.
