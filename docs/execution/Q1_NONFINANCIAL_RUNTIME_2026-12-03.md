# Q1 nonfinancial social and governance runtime

Source base: `3a2e43e8813911097cd83d12215cb84249981503`. Revision: the commit containing this document. Roles: architecture, implementation, author-side security review and regression QA. This is not quarter acceptance, financial activation or hosted-provider evidence.

## Requirement and implementation

Q1 follow/save, account/community interactions and scoped identity review must not disappear because a deployment selects test payments or has an unrelated real-payment switch. The shared social and governance adapters also expose financial and paid-learning operations: deleting their global payment checks without replacement would widen those operations.

- Social HTTP now validates the existing project `jnkqmlbkkvccnxrgkpno` in staging as well as production. Hosted mode, closed registration, explicit social/staging approval, publishable-key role and matching project URL remain required.
- An explicit nonfinancial operation allowlist separates discovery, profiles/drafts, follow/save/reactions, community/social actions, account controls, notifications and existing scoped creator-post review from the legacy financial-profile barrier. Existing feature flags and database authorization still apply. Draft pricing is metadata, not checkout or withdrawal authorization.
- Payouts, creator finance, every learning operation and unknown/unclassified operations retain the old social payment-profile restriction before any provider request. Existing route names, bounded JSON, bearer checks, current-session/student/admin checks and fixed RPC contracts remain unchanged.
- Governance nonfinancial reads/commands now use the shared approved-runtime/project reader instead of requiring a production label or a particular payment flag. Approved staging can exercise the actual scoped identity-review contract. Unapproved staging, inactive sessions/staff and missing stored capabilities remain denied.
- Governance finance and all paid-learning commands retain their production-only, non-test-payment profile before provider access. Explicit read-only mode still needs staging approval and denies every POST before authentication/provider calls. A payment flag cannot turn read-only mode into write access.

These changes do not supply a payment domain, authorize financial initiation, activate database policy, bypass human review, change a user's role or call a PSP. LiveKit still has separate legacy coupling; complete four-axis runtime separation remains unfinished.

## Local evidence

Tests were executed on 2026-12-02; this checkpoint was written on 2026-12-03 Africa/Lagos. Logs are in the parent workspace `outputs/v10-validation-2026-12-02/`.

- Initial red regressions reproduced nonfinancial payment coupling and foreign-project staging acceptance. One additional failure was an outdated synthetic fixture using the now-canonical project as its supposedly foreign project, not a new product defect (`social-governance-separation-red.log`).
- The additional staging-governance regression failed before removing its nonfinancial production-label coupling (`social-governance-staging-red.log`, 22 passed/one failed).
- `node --test packages/hosted-core/test/hosted-social-http.test.mjs packages/hosted-core/test/governance-read-api.test.mjs`: 34 passed (`social-governance-separation-targeted.log`). Includes follow/save under both payment profiles, revoked/ineligible/foreign sessions, exact-project denial, unknown-operation default denial, unchanged financial/learning barriers, scoped staff denial and all-POST read-only denial.
- `npm test`: 795 passed, zero failed (`social-governance-separation-unit.log`). The later staging regression is included in this final run.
- `python3 scripts/test-local-db-contract.py --execute`: all 17 current database workflow steps and both isolated restores passed (`social-governance-separation-database.log`). The runner used a fresh no-TCP, private-socket synthetic cluster and stopped it. No hosted database was accessed; this package changes no SQL.
- `npm run build --prefix apps/web` with hosted, approved staging/private media, creator/general-media gates enabled, test-payment flag true and real-payment flag false: passed; browser credential boundary inspected 512 artifacts (`social-governance-separation-build.log`). No secret values were printed or changed.
- The five existing creator/general-media/upload-recovery/mode browser specifications passed all 12 cases against a separately bound local server on `127.0.0.1:3134` (`social-governance-separation-browser.log`). API/Storage responses were intercepted fixtures. The server was stopped; this is not hosted acceptance.

No native or worker-image source changed in this package. Their earlier validation remains historical. Independent reviewer Lovelace was requested for the cumulative integration; inspect the returned review and any subsequent fixes before treating that gate as satisfied.

## Publication, remaining gates and repair

At the latest read, draft PR #94 still pointed to `250470ce42f13eff17d2143ba08c49bec03d5694`, with 12 successful historical checks. They do not certify the unpublished cumulative V10 integration or this package. The existing GitHub connector's selected `srdataml-droid` account has repository push permission; publication must still preserve both no-deployment guards, fast-forward only the approved review branch, and verify checks at the resulting exact SHA. No main merge or Vercel deployment is authorized.

The founder reports one Supabase connection. Its plugin is installed/enabled, but the latest project call returned `Unknown tool` before project access could be checked. Earlier denied/Hotel-only results are historical, not proof of the current connection's account or permissions. Do not create a second connection, query Hotel or request secrets as a workaround.

Q1 remains in progress: installed schema/definitions/grants, private verification and real Mux/worker/session/restore evidence, suitable official-signature worker capacity, email sending domain/delivery, independent review and exact-head CI are not replaced by local fixtures. Payment-domain/action separation, remaining LiveKit coupling and later-quarter native/commerce/social scope remain tracked. No quarter or 65/75/85/95/100 milestone is accepted here.

Rollback before any approved rollout: revert this package's commit on the review branch and repeat its local checks. This requires no data rewrite or migration. A separately approved future rollout must reconcile schema/role policies first; never toggle financial gates or relabel existing orders/assets merely to make a nonfinancial page available.
