# Provider connection checkpoint — 2026-11-29

## Scope and authorization

Q1 connection setup for the existing Worthkind Student Creators application. The founder authorized the open dashboards and Vercel environment configuration, then explicitly approved dedicated Mux Video read/write, playback-signing and LiveKit credentials. Roles covered: integration engineering, operations and verification.

Configuration changes are saved remotely; they are not proof of runtime acceptance. No deployment, media asset creation, room creation, database migration, account enrollment or financial operation was performed.

## Saved configuration

Destination: Vercel team `worthkind1`, project `student-creator` (`prj_fq5ApFZ1hkj0rDE8kBe5RV9Ch7cp`). The connector's Worthkind account matches the signed-in project owner. Environment metadata was checked with decryption disabled after saving.

| Variable | Type | Scope | Evidence |
|---|---|---|---|
| `LIVEKIT_URL` | Config | Production, Preview | Existing Student creator app project URL observed in LiveKit settings; stored as a `wss://` URL. |
| `LIVEKIT_PROJECT_ID` | Config | Production, Preview | Existing project `p_1im5tbzw1qr`. |
| `LIVEKIT_API_KEY` | Secret | Production, Preview | Dedicated service-account key named Student Creators server — Q1; observed under Other API keys. |
| `LIVEKIT_API_SECRET` | Secret | Production, Preview | Captured at creation and transferred directly to Vercel. |
| `MUX_TOKEN_ID` | Secret | Production, Preview | Dedicated token in the existing Student creators app environment; Video read/write only. |
| `MUX_TOKEN_SECRET` | Secret | Production, Preview | Captured at creation and transferred directly to Vercel. No Data, Robots or System permissions selected. |
| `MUX_PLAYBACK_SIGNING_KEY_ID` | Secret | Production, Preview | Dedicated playback signing key created in the same existing Mux environment. |
| `MUX_PLAYBACK_PRIVATE_KEY_BASE64` | Secret | Production, Preview | Base64 PEM envelope checked before transfer; no private key included in this document. |
| `MUX_WEBHOOK_SIGNING_SECRET` | Secret | Production | Callback registered for `https://student-creator.vercel.app/api/webhooks/mux`; delivery disabled pending receiver acceptance. |

Legacy aliases `livekit_apikey`, `livekit_project_url`, `livekit_project_id` and `mux_token_id` were updated to match their canonical settings. The strict configuration resolver rejects conflicting alias values, so both names must identify the same configuration. Original provider keys remain active; no key was revoked. Unrelated historical Mux candidates were not guessed or reassigned.

Vercel Secrets cannot be renamed or revealed. An attempted name-only rename of `resend_api` was rejected by Vercel without changing it; the application already supports that alias. Secrets remain write-only. No credential values belong in logs, screenshots, GitHub or this checkpoint.

## Remaining connection work

| Service | Observed state | Next required evidence/action |
|---|---|---|
| Mux | Token, signing pair and callback secret saved; callback disabled. | Verify adapter configuration, exact scanned source dispatch, signed playback and durable signed webhook receipt. Activate delivery only when receiver and environment gates are ready. Saved Vercel settings apply to a future deployment, not the existing deployment. |
| LiveKit | Existing project and dedicated server key saved. | Verify authenticated server API/room lifecycle, subscribe-only entry, host grants and active revocation through the application. |
| Resend | Signed in to founder-specified existing workspace; Worthkind creators app key exists with no activity; no verified sending domains. Existing Vercel `resend_api` retained. Founder confirms a sending domain is not yet owned and will be provided later. | Pending founder-owned sending domain/DNS and sender identity, followed by approved test delivery and recovery acceptance. Continue unblocked app implementation; keep hosted email acceptance unresolved. A Vercel subdomain does not prove ownership of an email-sending domain. Do not invent a sender. |
| Supabase | Rechecked through the connected account: `ACTIVE_HEALTHY`, 50 migrations (latest `20261127013650`), 67 public tables and RLS enabled on all 67. Both private buckets remain private. Invited onboarding policy is absent. | Existing migration/checksum reconciliation, invited onboarding activation and two-synthetic-account acceptance remain unresolved. Inspection ran in read-only transactions; no schema or row change included here. |
| Paystack | Founder reports merchant review in progress. | Test-mode connection and isolated accounting acceptance; commercial policy and live activation remain founder decisions. |
| Oracle / scan worker | Signed-in console inspected: `student-creators-app` is Running in London, Oracle Linux 9, `VM.Standard.E2.1.Micro`, 1 OCPU, 1 GB RAM, no public IP. Console reports this shape does not support resizing. | Suitable measured capacity, approved private access and exact-byte scanning/lease/health acceptance. No instance/network change or paid provisioning performed. The console session alone does not provide SSH access. |

## Verification and repair

Provider dashboards prove creation and configuration only. Vercel names/types/scopes were re-read after saving. No hosted media, email, live-session or payment journey is claimed by these settings. The same provider projects are currently shared by Production/Preview configuration; these names do not establish data isolation.

Keep the Mux callback disabled until accepted receiver activation. Forward repair for a credential issue: create or select an approved replacement, update canonical and legacy aliases together, verify configuration and a bounded provider request, then separately approve deployment. Keep previous provider keys until replacement acceptance; revocation is a separate reviewed operation. Do not attempt to retrieve write-only Vercel secrets as a rollback mechanism.
