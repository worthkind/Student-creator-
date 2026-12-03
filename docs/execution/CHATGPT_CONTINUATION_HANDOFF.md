# Worthkind Student Creators — continuation handoff

Prepared 2026-11-30. This document contains no credentials. Read the actual repository and current PR before relying on any historical checkpoint below.

Latest Q1 correction, 2026-12-03: [LiveKit runtime and token release](Q1_LIVEKIT_RUNTIME_2026-12-03.md). Approved staging/normal live-session access and attendance no longer depend on Paystack selection, while actual project/session/student/class/payment/provider gates remain. Class tokens are withheld if permissions/session change during signing. Local evidence: 799 Node, 35 targeted, 17 SQL steps/two restores, web build/512 browser artifacts, 14 intercepted browser cases, rebuilt actual worker/custom-signature smoke plus 44 embedded cases. Independent reviewer Dalton failed before findings; this correction has no independent approval and must remain a draft review candidate. Financial-domain/action separation and hosted acceptance remain unfinished. The preceding 8be85ec batch is published with all 12 exact-head CI checks green; refresh the actual head rather than applying that result to later commits.

Latest cumulative-review correction, 2026-12-03: [contact isolation and text-only creators](Q1_CONTACT_ISOLATION_2026-12-03.md). Independent review found three Important regressions, then isolated SQL reproduced each: contact-blocked canonical bodies, blocked broadcast participants, and lost follow/first-message/pre-contact blocking for text-only creators. Corrections preserve paid/private/activation rules and legacy campus contact. All 17 SQL workflow steps/two restores and 795 Node tests pass; final-graph SQL fixtures rerun the new denials. Lovelace's focused follow-up found no remaining Important/Critical issue in its inspected diff and reported 42 passing targeted Node cases; it did not independently run SQL. Exact-head CI and hosted acceptance remain pending. Seven original commit/tree objects are verified on GitHub, but object upload alone is not branch publication, CI or deployment.

Latest Q1 correction, 2026-12-03: [nonfinancial social and governance runtime](Q1_NONFINANCIAL_RUNTIME_2026-12-03.md). Follow/save, account/community actions and scoped identity review are independent of unrelated payment switches; approved staging can run nonfinancial staff commands. The shared adapters retain financial/paid-learning barriers, exact-project checks, stored capabilities, current sessions and all-POST read-only denial. Final local evidence: 795 Node tests, 34 targeted cases, all 17 database steps/two isolated restores, web build/512 browser artifacts and 12 intercepted creator browser cases. Independent cumulative review is requested, not presumed. The founder reports one Supabase connection; installed/enabled plus an `Unknown tool` result does not establish account/project access. Do not follow older notes insisting another connection exists. LiveKit/payment-domain/action configuration and hosted acceptance remain unresolved.

Latest Q1 runtime extension, 2026-12-02: [independent media mode](Q1_MEDIA_MODE_2026-12-02.md). `STUDENT_CREATORS_MEDIA_MODE=private|test|disabled` now drives the studio, Mux routes/store/worker domain and private source pipeline independently of deployment/payment switches. Missing mode preserves legacy selection; explicit invalid values fail closed. Private uploads still require quarantine/scanning and all existing gates. Local evidence: 788 Node tests, three web builds (512 browser artifacts each), 14 synthetic browser cases and rebuilt network-disabled real-engine/16-case worker checks. Full payment-domain/action separation, remaining social/LiveKit/governance coupling, independent review and hosted acceptance are unresolved. Read this update before following older notes that media selection is still necessarily production-derived.

Latest Q1 configuration correction, 2026-12-02: [authentication/payment separation](Q1_AUTH_PAYMENT_SEPARATION_2026-12-02.md). The shared dedicated Supabase reader no longer makes authentication availability depend on test/real payment switches. Actual synthetic route/session, content and signed-Mux boundary checks pass with financial controls unchanged. Final local evidence: 783 Node tests, hosted web build (512 browser artifacts), 11 creator-browser cases. Full runtime-mode separation remains unfinished; the package names the remaining consumer couplings. The latest Supabase calls now return `Unknown tool`, and browser control is disabled; do not treat earlier Hotel-only visibility as proof of the newly connected account's permissions or insist there is a second account.

Latest Q1 web extension, 2026-12-02: [private upload recovery](Q1_UPLOAD_RECOVERY_2026-12-02.md). The studio now exposes the existing immutable pre-dispatch replacement contract: fresh status/exact source check, explicit acknowledgement, retained old upload and deliberate new file selection. It does not overwrite quarantine bytes or retry uncertain Mux dispatch. Recorded local evidence: 778 Node cases, 11 enabled creator-browser and six disabled-feature browser cases, both web configurations (512 browser artifacts each), and all 17 database steps/two isolated restores. Read the package for exact evidence and external gates. Next unblocked Q1 work includes independent runtime-mode axes; no quarter has been accepted.

Latest Q1 operational extension: [scanner signature freshness and readiness](Q1_SCANNER_FRESHNESS_2026-12-02.md). Both scan queues now reject missing/stale loaded signature metadata before claiming work, recheck clean results, and expose separate bounded readiness/liveness checks. Recorded local evidence: 775 Node tests, web build and network-disabled real-engine/rebuilt-image checks passed; official-signature cloud capacity and provider acceptance remain unproven. Independent reviewer Kant stopped with a usage-limit error without findings; no review approval exists. After the founder reported reconnection, the target Supabase project still denied read access and the currently exposed connector listed only unrelated Hotel. Its tool schema has no named-account selector; do not claim this identifies the owner or that Primary is definitely the active connection. Select/reconnect access to the existing Student Creators project before hosted reconciliation. Do not touch Hotel, infer an outage or create a replacement project.

Latest local Q1 extension, 2026-12-02: [general creator video/Shorts](v10/GENERAL_MEDIA_2026-12-02.md) builds on local V10 checkpoint `7a5dcc0`. It removes mandatory course context across the existing hosted web creation/discovery and private authorization paths behind default-off runtime/database gates. Read its exact evidence and outstanding gates before following older “video still course-required” notes. The proposed 0035 migration is not installed on Supabase; no feature activation, push, deployment or financial action occurred. Do not mistake local regression success for real provider or native acceptance.

## What regular ChatGPT can actually do

- With the relevant tools and repository access: inspect code/PRs, propose or apply changes, run available checks, and update a review branch within the founder's authorization. Tool availability must be checked, not assumed.
- Without repository execution tools: review uploaded source, write complete patches, explain errors, design tests, review architecture and guide the founder through applying changes and running commands. Never claim a patch was applied, a command ran, or a PR was updated when it was only described.
- With an authorized browser: inspect existing provider dashboards and guide setup. Account authentication, new security-sensitive access, legal agreements and financial actions still have their own confirmation/handoff requirements.
- It does not automatically inherit Codex's checkout, browser sessions, credentials, goal record or ability to keep working after a reply. A repository connection may also be read-only. If access is unavailable, ask for the specific source files or command output needed, not passwords or tokens.

## Copy-paste instruction for the next chat

> Continue Worthkind Student Creators from the existing implementation, not from a new prototype. Read this handoff, the current repository, its applicable AGENTS.md instructions, PR #94 and the linked architecture/execution documents. The founder has already approved the product direction and four delivery quarters. Do not restart planning or ask me to repeat the brief.
>
> Work as architect, implementation engineer, security reviewer and tester. Be direct if an assumption is wrong. Reuse completed work, identify real gaps, fix them, and keep an evidence-based checklist. If tools permit execution, execute the next safe, unblocked Q1 task. If you cannot execute, say exactly what access is missing and provide concrete file changes or commands for me to apply. Do not invent activity, background work or completion.
>
> This is a social content-creator platform for students, NOT an LMS. Content can be stories, entertainment, campus life, parties/events, skills, AI, projects, personal experiences or other lawful original work. Student verification establishes creator eligibility and trust; it does not restrict content to courses. Campus is optional discovery/community context. Creators build portfolios and can earn from their work. Percentage-based platform revenue is intended, but the founder has not chosen a commission or complete payout policy. Do not invent them or promise instant withdrawal of every payment.
>
> Finish Q1 before advancing automatically to Q2, then Q3, then Q4. These are four outcome-based delivery stages, not calendar quarters and not proof that each contains equal engineering effort. Mark a quarter accepted only with evidence for its full requirements, not because one build passes. Do not reset the scope to an old Week 1-only plan. Do not discard its unfinished safety requirements either.
>
> Preserve the existing Supabase project and integrations. Keep replaceable provider adapters and narrow module contracts so new features do not break unrelated features. This is application/plugin infrastructure, not a request to install ChatGPT plugins or create microservices.
>
> Work on the review branch, preserve other branches/PRs, and verify exact-commit CI. Do not merge main, deploy to Vercel, apply hosted database migrations, enroll real students, initiate live charges/refunds/payouts, buy infrastructure or expose credentials without the separately required founder authorization. Local runs for review and synthetic tests are allowed. Follow tool-specific confirmation rules for provider/browser actions. Tell me what is implemented, tested locally, CI-verified, hosted-verified, incomplete and externally blocked separately.

## Repository and source of truth

- Repository: https://github.com/worthkind/Student-creator-
- Q1 review branch: `codex/q1-creator-journey`.
- Draft PR: https://github.com/worthkind/Student-creator-/pull/94
- Last inspected main: `1f3a9e9bd4d5ab333921fa5940d55f0dff9fc48d`. Refresh before integrating; never reset or overwrite newer changes.
- Existing worker PR #91, Shorts PR #92 and infrastructure PR #93 must be preserved. The Q1 branch incorporates the reviewed PR #93 changes as a proposed integration; main was not merged remotely.
- Existing app: https://student-creator.vercel.app/ . Its deployed version is not proof of the review branch's state.
- Local checkout, when available: `/home/noirxvii/Documents/Codex/2026-11-27/referenced-chatgpt-conversation-this-is-an/work/student-creators`.

Read these repository documents first:

1. `docs/execution/QUARTERLY_DELIVERY_AND_INTEGRATION_CONTRACT.md` — current delivery order and acceptance.
2. `docs/execution/Q1_CREATOR_JOURNEY_VALIDATION_2026-11-29.md` — implemented versus outstanding Q1 work.
3. `docs/execution/PROVIDER_CONNECTION_CHECKPOINT_2026-11-29.md` — actual provider setup and unresolved gates.
4. `docs/architecture/01_SYSTEM_CONTEXT_AND_CONTAINERS.md`.
5. `docs/architecture/02_DOMAIN_DATA_AND_SECURITY_CONTRACTS.md`.
6. `docs/architecture/03_ROLES_WORKSTREAMS_AND_RELEASE_PLAN.md`.

The original Sol/Terra reference files are outside the repository. If the next chat cannot access them, the founder can upload `FULL-PRODUCT-ARCHITECTURE.md` and `SCREEN-SYSTEM-MATRIX.md` from the parent workspace's `outputs` directory. A local path is not access permission or proof that a different chat can read it.

## Delivery quarters

### Q1 — verified creator journey: in progress, not accepted

Working web registration and current-session lifecycle; private student verification and scoped human review; creator profile/portfolio; broad creator feed/search; drafts/editing; safe private upload, quarantine, scanning, processing, moderation and publication; previews and authorized playback; follow/save; baseline communities and account controls.

Prove an eligible synthetic creator can complete the flow and a different authorized account can discover/view the content. Prove unverified publishing denial, cross-account privacy, block enforcement, unpublished-media denial and playback expiry. Hosted provider acceptance requires actual hosted evidence.

### Q2 — creator commerce

Paystack test checkout using server-priced amounts/reference/currency, durable verified webhooks, idempotent entitlements, balanced creator/platform journals, truthful earnings, refund/chargeback review, payout reservations and reconciliation. Separate pending/settled/available funds. Founder decides commission, fees, refund terms, payout timing and eligibility; no live money for tests and no invented instant-withdrawal guarantee.

### Q3 — social and real creator live

Visibility-aware comments, DMs, notifications, blocks/reports and public/private communities. Sender-scoped message idempotency and stable pagination. Real LiveKit creator broadcasting/discovery, subscribe-only viewer entry, host-controlled speaking/video and active revocation. Campus listings/events may support discovering goods/services and contacting sellers; do not imply escrow, delivery protection or guaranteed safe meetups.

### Q4 — Android parity and release readiness

Native secure sessions, account switching, feed/profiles, safe upload recovery, authorized playback, social/live, purchases/earnings and process-death recovery using shared server authorization. Resolve Google Play digital-payment channel requirements before enabling native digital checkout. Complete physical-device, accessibility, weak-network, scanner-capacity, alerts, isolated restore, rollback and release evidence. Founder controls actual enrollment and financial activation.

## Current code checkpoint

- Latest founder instruction: continue cumulative V10, independently verify its estimated 65% and complete remaining work without redesign. The archive is at `/home/noirxvii/Downloads/worthkind-q1-q4-review-v10.zip` (SHA-256 `aa1676e303ae36475ddb97fb0a8f1eba0139c49a880f201adda608364aafcd4f`). All ten patches replayed on exact base; four real conflicts are now resolved locally using canonical `student_text_private.posts` and migration 0034 for existing engagement, not a competing post store. Read `V10_ARCHIVE_RECEIPT_2026-12-02.md`, `v10/README.md` and `v10/API_CONTRACTS.md`. Newer draft/session, storage CI and search fixes remain. Do not request the archive again or claim 65% accepted delivery. Batch locally; the latest observed remote PR #94 is still draft at `250470ce42f13eff17d2143ba08c49bec03d5694`. No V10 push/Actions, deployment, hosted migration or live finance occurred.

- Final local integration validation: **756 Node tests**, **17 ordered database workflow steps and both private-socket restores**, **seven enabled creator browser cases**, **six disabled frontend browser cases**, and **both hosted production web build configurations** passed. See `v10/README.md` and parent `outputs/v10-validation-2026-12-02/`. Corrections cover accessible textarea labels/draft preservation, same-key comment-count recovery, duplicate feed IDs, visibility labels, seven unchanged Create options, null moderation decisions and post-read session/scoped-role rechecks. Native JVM assertions were rerun and retained debug APK signatures/manifests verified, not newly certified pinned Gradle/device acceptance. A fresh reviewer returned a usage-limit error, not a review; that gate is still pending. These results do not advance the delivery percentage or accept Q1.

- Creator-first local home/search/join copy, one global search, Shorts navigation, readable light/dark surfaces and removal of course-directory rails/Notes/Assignments feed tabs are on the review branch. No fake posts, users, views or earnings were seeded into the product.
- Invited identity foundations, status/recovery checks and migration-inventory tooling are proposed code, not proof that hosted onboarding is installed.
- PR #93's auth injection, LiveKit provider separation and shared bounded-response infrastructure were reconciled without discarding identity tests. Additional existing commits move Supabase configuration to `platform-core` and Mux transport to `mux-provider`. Compatibility entrypoints remain.
- Signed-in hosted feed cleanup preserves one global search, no repeated official intro for verified viewers, no classes mislabeled as creator broadcasts, and truthful empty-content states. V10 now contains proposed creator broadcasts with host permissions/removal and reconciliation; default-off flags and real LiveKit acceptance are still required. Classes remain independently accessible.
- Earlier UI-correction commit `cf8128688075d260c9b411633f5d699b2de63bf4` had all 11 GitHub checks pass. That is historical evidence, not acceptance for subsequent commits. Resolve the latest PR head and inspect all checks again.
- The preserved `codex/creator-infrastructure` source at `97b857c` and published `250470` remain recovery references. Their unactivated competing text migration is superseded locally by V10 canonical 0023 and the 0034 engagement adapter. Reactions/comments, exact cursors, account-scoped state and quota/isolation protections must not be silently removed. No hosted post store was migrated or activated. Do not blindly reapply the old branch or package patches on top of the already reconciled source.
- An optional 18-commit patch export is saved outside Git at `/home/noirxvii/Documents/Codex/2026-11-27/referenced-chatgpt-conversation-this-is-an/outputs/UNPUBLISHED_CREATOR_INFRASTRUCTURE.patch`. The founder can upload it if the next chat cannot read that local source branch. It is a review/recovery artifact, not an instruction to apply all commits, enable workflows or bypass quarter acceptance.
- The CLI credential lacked `workflow` scope, but the existing authorized GitHub connector published the approved identity checks in commit `8ebb27810aa667f05b19cd2481f5cf6066d9605e`; all 11 checks passed at that SHA. The creator-post package adds a dedicated enabled-feature browser job and applies the proposed production artifact to disposable schema variants. Check the actual latest head: an earlier successful run does not certify the later package. Workflow publication does not activate the hosted schema or permit deployment.

## Integrations and founder dependencies

| Provider | Established checkpoint | Still required |
|---|---|---|
| Supabase | Preserve `jnkqmlbkkvccnxrgkpno`; observed healthy, 50 installed migrations and 67 public tables with RLS enabled. Private identity/media buckets remain private. | Reconcile installed versions/source hashes/definitions/grants/dependencies. Invited onboarding policy was absent. Approved migration and two-account hosted acceptance remain unresolved. No new project/database. |
| Mux | Dedicated Video read/write token, playback signing pair and webhook secret saved as server-only Vercel configuration. Existing keys preserved. Callback delivery disabled pending receiver readiness. | Exact-byte scanned dispatch, reconciliation, processing, signed playback/renewal/revocation and durable webhook evidence. Configuration is not a successful runtime test. |
| LiveKit | Existing project and dedicated server key configured in Vercel. | Real room lifecycle, subscribe-only access, host grants and active removal/rejoin prevention through the app. Scheduling a class does not prove creator broadcasting. |
| Resend | Existing workspace/key; no verified sending domain. Founder explicitly says a sending domain will be obtained later. | Founder-owned domain, DNS verification and sender identity, then approved delivery/recovery tests. Do not fabricate a sender or block unrelated implementation on this. |
| Paystack | Founder reported merchant review in progress. | Confirm actual status, test-mode credentials and isolated commerce/accounting. No agreement acceptance or financial activation by assumption. |
| Oracle/worker | Existing instance was Running on Oracle Linux 9, `VM.Standard.E2.1.Micro`, 1 GB RAM, no public IP; console reported no in-place shape resize. | Suitable existing capacity/private access and measured Node 22/ClamAV scanning, durable leases, signature freshness, liveness/readiness and redacted alerts. Do not invent SSH access or buy a replacement host. |
| Vercel | Existing `student-creator` project; provider secrets saved for future runtime use. Both supported config roots suppress deployment for the Q1 review and identity-foundations branches. | Keep no-deployment guards. Environment changes are not evidence that the currently deployed app uses them. No redeploy, preview or main merge without separate instruction. |
| Firebase/Sentry | Optional, not proven configured. | Connect only if selected/needed, with consent and redaction. They are not excuses to stop Q1 coding. |

Never paste keys, passwords, OTPs, private signing material, personal identity evidence or bank details into ChatGPT, commits, screenshots or logs. Do not ask the founder to re-send credentials already stored in provider secret interfaces.

## Next engineering steps

1. Fetch the current review branch/main and inspect PR #94 at its actual head. Preserve all user edits and other PRs. Read the latest validation results instead of assuming the handoff is green.
2. Finish any remaining regression from this handoff package; run `npm test`, the web build, hosted frontend browser tests and the complete exact-head GitHub checks. Preserve existing access-control and community coverage when updating UI expectations.
3. Review the reconciled creator-post package and `Q1_CREATOR_POST_INTEGRATION_2026-11-30.md`, inspect exact-head SQL/browser CI and keep both activation gates off until the migration has a separately approved, verified installation. Finish broader general-interest video/photo creation without renaming course lessons or bypassing upload/scanning contracts.
4. Complete Q1's remaining identity/media path and hosted schema reconciliation. Separate deployment environment, media mode, payment domain and permission to initiate financial actions; do not couple normal authentication to whether test commerce is enabled.
5. Record any external acceptance gate precisely and continue other unblocked Q1 work. Do not mark Q1 accepted without the complete journey and denial evidence. Advance to Q2, then Q3, then Q4 only after each predecessor passes its full acceptance.

For every package record: quarter, actual source commit, changed contracts/modules, commands/results, exact-head CI, hosted/device evidence, reviewer, unresolved dependencies and rollback/forward repair. A document, green build or saved API key does not establish complete product delivery.
