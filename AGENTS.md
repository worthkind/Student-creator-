# Student Creators — engineering agent instructions (Q1 active)

You are working on **Worthkind Student Creators**, a creator-first social and commerce platform for eligible students. Content is not restricted to school subjects: stories, entertainment, skills, events and student life are valid content. Campus is optional discovery/community context. This is **not** Worthkind Flow, Hotel OS, an LMS, or a prototype-only rebuild.

## Binding objective
**Finish and verify Q1, then proceed sequentially to Q2, Q3 and Q4.** The founder superseded the historical Week 1-only schedule. Follow `docs/execution/QUARTERLY_DELIVERY_AND_INTEGRATION_CONTRACT.md`; preserve unfinished foundational safety gates. Reuse the existing Next.js/Node app, existing provider modules and security tests. Do not launch, onboard real students or widen the pilot without separate authorization.

**Canonical repository:** `worthkind/Student-creator-`. **Tracking:** GitHub Issue #34, plus linked Issue #10 (identity), #11 (commerce), #12 (pilot), #23 (hosting), #24 (privacy), PR #32 (institutional appeals) and PR #35 (Mux signed playback foundation). Avoid the outdated former owner and do not overwrite existing main changes.

## Self-directed work loop
1. Inspect current `main`, open PRs, CI evidence at the **exact head SHA**, and #34 comments. Never treat previous green runs as evidence for new commits.
2. Pick the next highest-priority, safe, unblocked **Q1** requirement. Inspect source and relevant tests first, including existing branches/PRs, so completed work is reconciled rather than recreated. Use the approved `codex/q1-creator-journey` branch/PR #94 for proposed integration; preserve other branches and do not merge main. Keep changes isolated, reversible and evidence-backed.
   Before introducing external code, inspect upstream `LICENSE`, exact revision, source, dependencies, telemetry/tracking, network calls and execution scripts. A public repo without an appropriate license is not copyable. Stage permitted upstream snippets with attribution and their full license under `references/` **for review only**, never automatically import/run them. Historical `tasks/Wxx-name/` folders remain implementation references, not a replacement for the founder's quarter sequence.
3. Implement the real behavior with explicit authorization, error handling, and negative tests. A standalone helper or proposed schema is **not** a wired production integration.
4. Run local targeted tests, then verify GitHub's complete job results (unit tests, build, paid-media browser, browser acceptance, PostgreSQL contract). Fix failures; preserve security invariants.
5. Record commit SHA, exact commands, CI run links, verified outcomes and blockers in execution checkpoints and the linked tracker. Accept Q1 only against its full contract, then proceed to Q2–Q4 in order. Mock activity, saved credentials and build passes are not hosted acceptance.

## Foundational gates carried into Q1
- **Identity/data:** preserve existing Supabase project `jnkqmlbkkvccnxrgkpno`; no replacement project/database. Require actual Auth/session checks, reconciled schema with least-privilege RLS, private media/identity buckets, verified cross-account denials and isolated backup restore. Disposable synthetic database tests are allowed; hosted migrations require separate approval.
- **Video:** Mux signed-only assets, ownership-controlled uploads, webhook signature and idempotency, server-authorized short-lived playback, processing and deletion states, and player acceptance.
- **Communication/classes:** verified Resend sending/recovery and notifications; role-scoped LiveKit room/token lifecycle. Don't present calendar scheduling as live streaming.
- **Payments:** Paystack **test mode only**, verified server amounts/reference/NGN currency/signature, atomic idempotent entitlements, replay/refund/chargeback tests and non-withdrawable synthetic accounting.
- **Deployment/quality:** Vercel staging configuration with correct server-side variable names, all required exact-head CI jobs green, security and device acceptance, and real end-to-end tests. Sentry/Firebase when configured.
- **Governance:** admin-only moderation, student verification and appeals (never automatic approval), private student-ID handling, creator rights, strict role isolation.

## Existing verified constraints
Vercel includes canonical and legacy lowercase names such as `supabase_url`; **never log, echo, commit, or paste values**. Compatible server-only configuration adapters exist. See `docs/execution/PROVIDER_CONNECTION_CHECKPOINT_2026-11-29.md` for the recorded healthy Supabase project, installed migration/table inventory and approved Mux/LiveKit configuration. Those observations must be refreshed for acceptance; configured credentials do not prove functioning integrations. Resend has no founder-owned sending domain yet. Continue unblocked Q1 work without inventing a sender.

## Hard boundaries
No public deployment, live payments, purchases, spending, real student enrollment, student ID submission, synthetic-to-real balance conversion, force-push, or destructive production migration without explicit founder authorization. Do not introduce fake app activity. A Friday pitch does not waive these gates. If a service cannot be reached, report the precise blocker and implement independently testable code rather than inventing success.

## Reporting
Separate **implemented**, **locally tested**, **CI verified**, **hosted tested**, and **not yet integrated**. The existing hourly engineering follow-up may advance authorized work, but do not claim unattended execution or future completion unless a run actually performed it. Preserve creator-first UX and the Stitch design handoff independently from backend changes.
