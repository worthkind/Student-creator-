# Student Creators — Quarterly Delivery and Integration Contract

**Owner:** Founder / product owner

**Architecture baseline:** Sol's full-product architecture and Terra's delivery plan, plus `docs/architecture/01_SYSTEM_CONTEXT_AND_CONTAINERS.md`, `02_DOMAIN_DATA_AND_SECURITY_CONTRACTS.md`, and `03_ROLES_WORKSTREAMS_AND_RELEASE_PLAN.md`.

**Purpose:** execute the agreed product in four outcome-based stages. Q1–Q4 mean four sequential 25% delivery targets, not calendar quarters.

**Status:** Q1 is the active delivery target. No quarter is accepted by estimates, mock screens, or code presence alone.

## Product contract

Student Creators is a creator-first social and commerce platform for eligible students. It is not an LMS. Student verification establishes eligibility and community trust; it must not restrict content to school subjects. Creators may publish stories, life, skills, entertainment, useful knowledge, events, campus activity, and other lawful content. Viewers discover and pay for creator content under explicit access terms. Campus is an optional context/filter for relevant people and activity, not a prerequisite for the global creator feed. Creator-content payments and peer-to-peer goods sales are distinct transaction types.

The user-facing experience should lead with content and creators. Remove duplicate search affordances, course/assignment-first navigation, and empty school-directory rails when they do not serve the current user. Communities remain a useful destination, not a substitute for the content feed. Live listings must represent actual provider-backed sessions; never fabricate them.

## Delivery stages and acceptance gates

### Q1 — Core creator journey (first 25%)

Deliver the working web foundation end to end: student registration and private verification; creator identity/profile; creator-first feed and discovery for general content; create/edit/draft; safe upload, processing, moderation and publish; public previews and access-authorized playback; follow/save; baseline communities and account controls. Search remains available once in the global header and searches creators/content, not only courses. Campus filters and communities are optional context. `Notes` and `Assignments` do not define the feed taxonomy.

**Acceptance:** a synthetic student can register, submit private verification through the supported review flow, gain eligible creator access after human approval, publish approved general-interest content, and have another authorized account discover and view it according to visibility/price. Demonstrate denial for an unverified publisher, cross-account privacy, blocked users, non-published media, and expired playback grants. Do not claim provider acceptance without hosted evidence.

### Q2 — Creator monetization (second 25%)

Deliver server-priced creator content checkout in Paystack test mode; durable provider verification; idempotent entitlements; balanced creator/platform ledger; earnings views derived from ledger; refund/chargeback review; payout reservations and reconciliation. Commercial terms (commission, fees, access duration, payout timing) require founder policy decisions. No guaranteed instant withdrawal. No real charge, refund, or transfer during tests.

**Acceptance:** synthetic/test transactions cover mismatch, replay, concurrency, uncertain provider response, reversal, and accounting invariants. Real-money activation stays separately gated by founder approval and merchant/provider acceptance.

### Q3 — Social, live and campus activity (third 25%)

Deliver creator interactions (comments, DMs, notifications, blocks/reports), public/private communities and events, and actual LiveKit creator live experiences with viewer discovery and host-controlled speak/share permissions. Campus-tagged marketplace posts may let students discover local goods/services and contact sellers. Keep resold goods separate from creator digital entitlements; do not imply platform escrow, delivery protection, or safe meetup guarantees without an implemented policy and operation.

**Acceptance:** authorization, membership, block, moderation, revocation, idempotent retry and pagination checks; real provider evidence for live sessions; reports and unsafe meetup guidance; no listing or stream shown as live unless source state confirms it.

### Q4 — Android parity and controlled release (fourth 25%)

Deliver native Android parity for identity/session lifecycle, feed/discovery, profiles, upload recovery, authorized playback, social/community/live, purchases and earnings. Finish accessibility, weak-network/process-death recovery, observability, worker capacity, migration/restore/rollback evidence, provider operational runbooks and release controls. Resolve Android digital-payment distribution requirements before native checkout.

**Acceptance:** exact proposed-commit CI; supported physical-device and accessibility evidence; real provider/worker/restore evidence; no unresolved critical security/privacy defects; founder approval for enrollment and any live financial action. No Vercel deployment without separate explicit instruction.

## Modular integration/plugin contract

Here “plugin/provider infrastructure” means replaceable application modules and provider adapters in the existing modular monolith—not ChatGPT plugins, a new database, or premature microservices.

- Feature modules own domain rules and depend on narrow ports/contracts. Provider-specific SDKs, secrets and wire formats stay behind adapters at the composition boundary.
- Web routes, native clients and background workers call the same server authorization and domain services; clients never receive service credentials.
- Every adapter provides explicit configuration validation, bounded errors/timeouts, idempotency/retry behavior, readiness reporting that does not expose secrets, and contract tests. Keep local/test adapters separate from hosted providers and never label a mock as hosted acceptance.
- Preserve existing routes unless a contract change is necessary. Document actor, request/response, permissions, errors, pagination/retries, and data ownership before changing an API.
- Keep Supabase project `jnkqmlbkkvccnxrgkpno`; use existing provider/database configuration. Do not create a new database, apply hosted migrations, or expose private values as part of this plan.

## Provider/API dependency register

Status distinguishes repository code from account connectivity. **Configured** is not evidence of a successful real request. The founder should connect/configure a provider only when its listed stage is reached; send keys only through the approved provider/hosting secret interface, never chat, GitHub, logs, or screenshots.

| Provider / API | Product use and stage | Repository boundary | Founder input / acceptance still required |
|---|---|---|---|
| Supabase Auth, Postgres, Storage | Student session, verified roles, profiles/content/social data, private verification/media; Q1 onward | Hosted runtime/auth/content adapters; RLS and migrations in `db/` | Existing project only. Confirm approved service credential names/secret location when needed; prove actual authenticated owner and cross-account reads/writes, installed migration state and RLS. No hosted migration without approval. |
| Mux Video API + signed playback + webhooks | Q1 creator upload, processing, moderation state and protected playback | Mux adapter in hosted-core; webhook and media routes | Confirm API token, signing key pair and webhook signing secret are present in server-only configuration. Validate real upload, signed playback, webhook and revocation. Never expose token/signing material to browser. |
| Resend email API | Verification/recovery and important account notices; Q1 | Notification/email provider adapter | Connect server API key and verified sending domain/from identity through secret manager; verify delivered message and recovery token lifecycle. Do not block unrelated work while unavailable. |
| LiveKit API and WebRTC SDK | Real creator live sessions and moderated participation; Q3 (classes can remain independently scoped) | LiveKit token/room adapter and webhooks; browser/native SDK boundary | Server URL, API key/secret, webhook validation and supported client SDK. Verify hosted room lifecycle, viewer permissions and active revocation. Never treat calendar rows as live broadcasts. |
| Paystack API/webhooks | Paid creator content and test accounting; Q2 | Paystack server adapter, webhook ingress, ledger/entitlement services | Merchant setup, test-mode secret, test mode and verified webhook path. Confirm exact amount/reference/currency from server. No live keys/actions for tests. Founder decides fees/refunds/payout policy before live activation. |
| Firebase Cloud Messaging (optional) | Push notifications if in-app/email notices are insufficient; Q3/Q4 | Notification adapter only | Connect Firebase project and server credentials only if push is selected; verify device tokens, opt-out and delivery. Not a Q1 blocker. |
| Sentry (optional) | Redacted error telemetry and release health; Q4 readiness | Observability adapter | DSN/project and source-map upload credential through secret manager if selected. Prove no ID evidence, message bodies, tokens, or payment secrets enter events. |
| ClamAV worker / existing VM | Scan quarantined upload bytes before provider dispatch; Q1 media safety gate | Worker adapter/queue leases and deployment files | Suitable existing host capacity, secure access, Node 22, ClamAV signatures/freshness, durable storage/leases and alerts. Current reported small VM is not accepted until measured. No credentials in chat. |
| GitHub Actions | Exact-commit CI, not product runtime | Existing workflow | Required checks and workflow permission for authorized workflow edits. A green old SHA is not evidence for a new commit. |
| Google Play Billing policy/API | Android digital purchases only after distribution decision; Q4 | Native commerce adapter boundary | Founder review of applicable Play payment requirements; do not enable direct Paystack digital checkout in Android before resolution. |

### Requesting missing access

When a stage reaches a provider without verified access, report the exact provider, environment (sandbox/test vs live), secret names required, where the founder should configure them, the real acceptance action, and which work remains unblocked. Never ask the founder to paste a secret into chat. Do not sign in as the founder unless a user-owned browser session is explicitly available and the action is within scope. No payment or live enrollment is initiated for verification.

## Progress/evidence log

For each package record: quarter and scope; source commit; changed modules and API contract; local test/build results; exact-head GitHub CI; hosted/provider/device evidence; reviewer; remaining API dependencies; and rollback/forward-repair procedure. Mark states `not started`, `in progress`, `accepted`, or `external gate`; do not substitute a percentage for evidence.

The built-in full-platform goal is active as of 2026-11-29. Continue Q1, then Q2–Q4 in order when each predecessor's acceptance gate passes; record each transition here. A goal record does not prove that a separate background worker is running.

The founder additionally authorizes using the signed-in provider dashboards to obtain application connection settings and save required server credentials in the existing `student-creator` Vercel project. This includes the dedicated Mux Video/playback and LiveKit keys explicitly approved on 2026-11-29. Preserve existing provider keys, do not expose credentials in repository artifacts, and keep deployment and live financial activation separately gated. See `PROVIDER_CONNECTION_CHECKPOINT_2026-11-29.md` for actual changes and remaining acceptance.
