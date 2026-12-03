# Invited identity onboarding

Local, additive Week 1 foundation. No hosted migration, enrollment, policy activation or grant of creator eligibility has occurred.

`POST /api/account/onboarding` accepts only JSON `{}` with a current session and exact configured HTTPS Origin. The server derives actor and invitation digest; the browser cannot choose a user, role, institution or expiry. The identity screen can initialize an invited request when owner account state shows no existing profile or requests. Ordinary sign-in is unchanged.

Activation is deliberately two-stage: `STUDENT_CREATORS_INVITED_ONBOARDING_ENABLED=true` plus an operator-configured, enabled singleton `invited_identity_onboarding_policy`. The policy pins an existing confirmed nonanonymous Auth user, matching requested invitation digest, active institution and finite absolute request expiry. There is no default eligibility/retention duration. Only a reviewed operator may configure it; service_role has initializer execution, not direct policy-table access. Keep existing project and registration/auth/one-seat guards.

The initializer locks policy state and creates one unverified neutral profile and pending manual verification request atomically. Retries return the same request and current status. They never reopen terminal/expired requests, extend expiry, overwrite existing profiles or silently adopt unrelated requests. Disabled, inconsistent, suspended, staff, banned, anonymous (including unknown/null status), unconfirmed and deleted identities fail closed. No public/staff/private-evidence table grant is widened.

## Validation

Run from repository root:

```
node --test apps/web/lib/hosted-account-onboarding.test.mjs apps/web/lib/hosted-creator-client.test.mjs
bash tasks/W01-invited-onboarding/test-concurrent-initializers.sh
npm test
npm --prefix apps/web run build
```

The shell harness uses only synthetic records in its owned disposable `postgres:17-alpine` container, no published ports and no container network. It applies the prerequisites/new SQL and rollback contract tests, then runs separate initializer sessions. It asserts an observed PostgreSQL lock wait, equal result/request ID and exactly one profile/request. Its exit trap removes only that container and temporary outputs. Docker and the official PostgreSQL image are required. CI registers both the SQL contract and separate concurrency harness; successful local execution is not an exact-commit CI result.

## Release and repair

Reconcile installed definitions and migration history before an authorized forward migration; do not replay existing SQL by filename. The new policy is absent/disabled by default. Founder authorization and actual hosted owner/cross-account/session evidence are required before activation. Scanner, private evidence review, native transport and provider acceptance remain separate gates.

Disable the feature flag/policy to prevent new initialization without deleting data or breaking sign-in. Retain existing request IDs/history. Conflicting or corrupted records require reviewed forward repair, not automatic recreation. Never run the disposable test harness against hosted Supabase or substitute synthetic confirmation for actual eligibility review.
