/home/noirxvii/.bashrc: line 45: /home/noirxvii/.var/app/com.visualstudio.code/data/../bin/env: No such file or directory
/home/noirxvii/.bash_profile: line 10: /home/noirxvii/.var/app/com.visualstudio.code/data/../bin/env: No such file or directory
# Q1-03 Identity Evidence — 2026-12-03

## Status

**In progress — local security regression fixed and verified; hosted acceptance remains gated.** This receipt does not mark Q1-03 or Q1 complete.

## Scope

During private student-ID evidence upload, the handler previously checked the current session before storage, but not after the potentially slow immutable storage write and before changing the evidence record to quarantined. A session revoked during that write could therefore still finalize the upload.

The handler now revalidates the same authenticated user after the write and before finalization. A revoked session receives `401 AUTH_REQUIRED`; the evidence record is not advanced to quarantine. The regression test simulates revocation at each asynchronous boundary, including during the storage write.

## Verification evidence

- Regression reproduced before the fix: the upload returned `202` instead of the expected `401` after session revocation during storage.
- `node --test --test-name-pattern='upload revalidates the current session' packages/hosted-core/test/private-identity-api.test.mjs` — passed.
- `node --test packages/hosted-core/test/private-identity-api.test.mjs packages/hosted-core/test/identity-resubmission-api.test.mjs` — 16 passed, 0 failed.
- `npm test` — 799 passed, 0 failed.
- `python3 scripts/test-local-db-contract.py --execute` — 17 database workflow steps and both isolated restores passed using a disposable local PostgreSQL cluster. No hosted Supabase database was accessed.
- `git diff --check` — passed.

## Limits and next acceptance work

- These checks establish local behavior only; they do not prove hosted Supabase Auth/Storage behavior, scanner operation, or real reviewer flow.
- Hosted two-account authorization and cross-account isolation evidence is still required, using the existing Supabase project only and without making hosted changes as part of this task.
- If a session is revoked during storage, the immutable private object may remain associated with its still-reserved evidence row. A refreshed owner can retry the exact same bytes; storage deletion was deliberately not added because it could race with a valid retry.
- No live enrollment, financial action, deployment, hosted migration, or Vercel deployment was performed.
- Branch: `codex/q1-creator-journey`. Record the published commit and exact-head CI outcome on the execution board; do not close this task until hosted identity acceptance is evidenced.
