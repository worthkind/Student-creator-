# Hosted Supabase read-only checkpoint — 2026-11-29

## Scope

Read-only inspection of the existing Student Creators project `jnkqmlbkkvccnxrgkpno`. No migration, row mutation, storage upload, or provider operation was performed. This checkpoint does not certify a hosted user journey.

## Observed state

- The project reports 50 applied migrations; the latest is `20261127013650` (`student_creators_short_format`).
- The public schema contains 67 tables. The connector reports RLS enabled on all listed public tables; all are empty except `manual_verification_policy`, which contains one row.
- The proposed `public.invited_identity_onboarding_policy` relation is absent. The local Week 1 onboarding migration is not installed.
- Both `student-creators-private-identity` and `student-creators-private-media` buckets exist with `public = false`. The identity bucket limits uploads to 5 MiB and JPEG, PNG, or PDF; the media bucket limits uploads to 100 MiB and MP4, WebM, JPEG, PNG, or VTT.
- `storage.objects` has RLS enabled and the inspected project has zero policies on it. Therefore, do not assume direct client object access is enabled. Private buckets alone do not demonstrate a working authorized upload, review, playback, or deletion journey. Verify that any server-mediated access is owner-scoped and that cross-account access is denied before enabling media workflows.

## Storage implementation review

- Identity and media adapters use server-only Supabase credentials for private object writes/reads. Identity upload first authenticates the caller and reserves an object through a database RPC; reviewer access is checked again after the object read. Media upload likewise reserves through a database RPC before requesting a signed upload URL. This is the intended reason the browser does not need direct `storage.objects` policies.
- The local storage acceptance test exercises server-side round-trip, direct anonymous/two-user download/list/sign/upload denials, and cleanup of exact random fixture keys. It uses a synthetic fetch/storage fixture; it is not hosted evidence.
- `scripts/verify-hosted-storage.mjs` is designed to repeat these checks using two distinct, explicitly synthetic hosted accounts and exact-key cleanup. It has not been run against the connected project in this checkpoint.

## Vercel configuration names-only check

The `student-creator` project's environment metadata was read with decryption disabled; no environment value was changed. Non-secret flags show hosted mode, project ref `jnkqmlbkkvccnxrgkpno`, public registration disabled, real payments disabled, and Paystack test enablement disabled. The records are scoped to both Production and Preview. `STUDENT_CREATORS_ENVIRONMENT=staging` and `STUDENT_CREATORS_STAGING_APPROVED=true` do not make the referenced existing project an isolated staging database.

- The `livekit_project_url` and `livekit_apikey` names exist, but `livekit_api_secret` does not. The readiness checker now requires URL + API key + API secret before reporting LiveKit ready; it returns only a boolean and never returns the secret.
- Mux has candidate names such as `mux_token_id`, `mux_secret_key`, `mux_signing_key`, and the misspelled `mux_sigining_secret_key`. These do not establish the exact roles required by the current code: `MUX_TOKEN_SECRET`, `MUX_PLAYBACK_SIGNING_KEY_ID`, `MUX_PLAYBACK_PRIVATE_KEY_BASE64`, and `MUX_WEBHOOK_SIGNING_SECRET`. Do not guess which candidate secret belongs to which role.
- Paystack variable names exist, but `STUDENT_CREATORS_PAYSTACK_TEST_ENABLED=false`; key validity and test-mode API acceptance have not been verified. No checkout was initiated.
- The protected `/api/internal/health` report now includes provider-configuration booleans and safe issue codes. It does not perform provider calls, declare release approval, or include secret values; local tests cover this output.

## Local verification evidence

- On `codex/week1-identity-foundations`, `npm test` passed 600 tests.
- `bash tasks/W01-invited-onboarding/test-concurrent-initializers.sh` passed against disposable PostgreSQL; concurrent initializers returned one request and created one profile/request.
- `bash tasks/W01-identity-status/test-owner-status.sh` passed against disposable PostgreSQL, including current-session and cross-account denials.
- The migration inventory found no duplicate production version in this branch. The creator-post branch also contains a local `0021` migration; the new inventory test will flag duplicate production numbers when both changes are integrated.

## Not verified / next gates

- No hosted auth or invite journey was run. No hosted storage operation or cross-account storage denial was tested.
- No candidate migration was applied. The installed version history has no source checksums, so repository file hashes cannot be asserted as hashes of installed SQL.
- Next obtain two approved synthetic hosted test accounts, run the existing storage verifier, record its exact outcome, then address any observed gap. Keep the hosted project unchanged until review and explicit approval.
- Exact-head GitHub CI has not run for the current local Week 1 branch. No push, PR, or Vercel deployment was performed.
