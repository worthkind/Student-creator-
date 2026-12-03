# V10 continuation and reconciliation — 2026-12-02

## Intake and scope

The founder requested continued implementation from a cumulative V10 package, independent verification of the estimated 65%, and completion of the remaining work without redesigning working interfaces. The complete product goal remains active; this document does not narrow that goal to text posts or green compilation.

**V10 is now located and independently replayed.** The supplied `/mnt/data` location is not mounted here, but the actual archive and identical numbered copies were found in Downloads. Read `V10_ARCHIVE_RECEIPT_2026-12-02.md` for exact hashes, ordered replay and complete-source validation. This supersedes the earlier missing-package checkpoint.

| Required package evidence | Current state |
|---|---|
| V10 archive and handoff | Located and read; full receipt linked above. |
| Published checksum manifest / provenance | 179/179 file digests and all ten patch digests match; no independently signed provenance. |
| Cumulative patches 1–10 | Sequential replay on exact base passed, including all supplied preimages/postimages. |
| Patch-to-branch classification | Four real three-way conflicts resolved locally to V10 canonical text plus the 0034 engagement adapter; fresh whole-branch review remains pending. Newer draft/session, storage CI and search fixes are preserved. |
| 65% baseline | Fixed package inventory of 13/20 clusters, not independently accepted completion. |

## Actual repository reconciliation

- Refreshed main: `1f3a9e9bd4d5ab333921fa5940d55f0dff9fc48d`.
- Refreshed PR #94 head: `d3627327c31d442a1294e89b92c24812022d4c58`, branch `codex/q1-creator-journey`, draft and open. PR prose still described an older commit and is not authoritative for the current code.
- Preserved and merged newer remote commits `07dcd9a` and `d362732`: private-evidence writes and assembled account-state responses recheck current sessions/roles. Local reconciliation commit: `ace6e6f`.
- Retained the six existing creator-text-post integration commits and their reviewed corrections described in `Q1_CREATOR_POST_INTEGRATION_2026-11-30.md`; these are not asserted to be the missing V10 patches.
- Kept the existing source branches and PRs intact, the original provider adapters, both Vercel deployment-suppression roots, closed activation gates and private-storage rules. No hosted migration, enrollment, merge, deployment or financial operation occurred.

## New review findings and corrections

1. **Privileged draft-write boundary:** an initially valid session/profile could be revoked or moved to a different institution while metadata was read, before the service-backed draft insert. Added final actor/session and current-profile checks before persistence. Two regressions first returned 201 unexpectedly, then passed with 401/403 and zero inserts/audit writes. This closes that observed handler window; it is not a claim of atomic multi-service revocation or hosted acceptance.
2. **Duplicate search summary:** server-rendered nested discovery repeated the query summary already owned by the search page. The browser's strict selector exposed the duplicate before hydration. Suppressed only the nested summary in search context and added an exact-count assertion; no layout redesign or working search replacement.
3. **Missing migration coverage:** current database CI omitted `db/migrations/0009_private_storage_buckets.sql`. Added a guarded, disposable minimal Storage schema fixture with real RLS and client table grants, applied the actual migration, and ran existing read/write denial contracts. The fixture is not a Supabase Storage service emulator and does not prove object-upload or signed-download HTTP behavior. A migration-inventory regression first identified the missing file, then passed after the schedule correction.

## Evidence and remaining implementation

The following table records the earlier `250470` branch package, not V10. Fresh V10 baseline evidence is in the archive receipt. Successful unit/browser/SQL checks certify covered contracts only, not complete product scope or production readiness.

| Fresh command / environment | Observed result before publication |
|---|---|
| `npm test`, Node 22.23.1 | 627 passed, zero failed. |
| Hosted production web builds with creator-post flags false, then true | Both passed; 451 browser artifacts inspected for server-secret exposure in each build. |
| Disabled-feature `e2e/hosted-frontend.spec.mjs`, isolated port 3100 | Six passed after the duplicate summary correction, including responsive/account/community/checkout UI contracts. |
| Enabled-feature `e2e/creator-posts.spec.mjs`, isolated port 3100 | Five passed, including both moderation queues, same-key replay and account switching. |
| Current workflow's ordered database steps on private-socket PostgreSQL 18.6 | All 16 steps and both native isolated restores passed. Every current core/production migration is now explicitly scheduled, including the previously omitted private-storage artifact; GitHub's PostgreSQL 17 still requires its own exact-head result. |
| `bash scripts/test-android-catalog.sh` | Catalog 52, session 28, instrumentation-parser 8 and APK-verifier control-flow 10 JVM checks passed. These are not device tests. |
| Pinned Android build script | Gradle 8.11.1 download terminated at its 180-second timeout before compilation. Not a successful canonical build. |
| Cached Gradle 8.14.3, checksum-verified Temurin 17, existing SDK 36: `:app:assembleDebug :app:assembleDebugAndroidTest :app:lintDebug` | Passed, 69 tasks executed in 30 seconds. APK signatures, package IDs, API levels and matching test signer verified by `scripts/verify-android-internal-apk.sh`. No release signing, installation or upload. This does not replace pinned Gradle 8.11.1 CI or device acceptance. |

Android source was unchanged from reconciliation commit `ace6e6f`. Debug APK SHA-256: `b69158dce810a1db4aebe3704a5487f39a698c02349a60e10c725b9eeb0b0b62`; instrumentation APK: `66f317848c3524810dc31e3a1d46efefd69e0bbdeb9848d5f59350f2d2b224f9`. Gradle deprecation warnings remain; lint success is not a statement of zero warnings. The local SDK has no emulator executable, so no local Android instrumentation/device run is claimed.

The native PostgreSQL replay initialized a fresh directory with no TCP listener, ran the checked-in workflow order against synthetic data, restored only into local disposable targets and stopped/deleted its cluster. The Storage fixture grants client CRUD but no RLS policy, so read/write denial is not merely a missing table-grant result. API/browser fixtures are test-only, not simulated product activity. No real provider or physical-device journey is certified by this table.

| Requested workstream | Authoritative next acceptance evidence / remaining gap |
|---|---|
| Course-independent video publishing | Existing hosted draft API/studio still require a course; commerce/discovery SQL also join course rows. A complete additive domain/schema/API/UI migration and general-interest publish→scan→moderate→play test are needed, preserving course-scoped routes. Making a selector optional alone is insufficient. |
| Commerce | Existing Paystack, journal, entitlement, reversal and payout code/SQL must be reconciled against V10 and exercised with synthetic/provider test-mode evidence. Commercial policy is undecided; no live activation or invented instant withdrawal. |
| Notifications | Existing notification data/API/UI require end-to-end visibility, block, pagination and delivery evidence. Resend delivery remains externally gated by the founder's future sending domain. |
| Native creator controls, Android social/media | Inspect existing branch/native work and V10 before recreating features. JVM contracts and APK compilation are distinct from emulator/physical-device, account-switch, upload, playback and social acceptance. |
| Database | Execute the dependency-ordered current graph on disposable PostgreSQL, including both schema variants, default-deny storage and isolated restores. Reconcile V10 additions when supplied. No hosted application without separate approval. |
| Accessibility and release | Preserve the interface; test keyboard, screen readers, large text, contrast, mobile layouts, weak networks and process recovery. Real devices, scanner capacity/access and approved hosted restore remain unresolved gates. |

## Evidence-backed milestone ledger

These are requested reporting thresholds, not percentages awarded for passing a build. A reconciled full-scope requirement denominator and evidence per requirement must be established before numerical advancement.

| Threshold | Status | Required basis |
|---|---|---|
| 65% | Provisional fixed 13/20 package inventory, not accepted delivery | V10 integrity/replay and local integration checks exist; fresh whole-branch review and full behavior acceptance are not established. |
| 75% | Not claimed | Baseline verified and the corresponding implementation requirements actually met, including course-independent publishing rather than renamed lessons. |
| 85% | Not claimed | Further complete commerce/notification/native feature contracts and their adversarial integration evidence. |
| 95% | Not claimed | All independently executable implementation/build/regression/accessibility work passes; external gates explicitly listed. |
| 100% implementation | Not claimed | Every agreed implementation requirement satisfied and independently verified; no simulated functionality or concealed missing work. |
| Production readiness | Not claimed separately | Real provider/device/worker/restore acceptance, approved business policy and founder release authorization. Implementation 100% alone cannot authorize launch. |

## Batching, handoff and repair

Batch local validation before a single review-branch update to conserve Actions credits. Preserve a moved remote head rather than force-pushing. Publish immutable tested content and inspect CI at the resulting exact SHA. Keep `CHATGPT_CONTINUATION_HANDOFF.md` current and credential-free so another authorized chat can continue; ordinary ChatGPT cannot be assumed to inherit local files, terminals or provider sessions.

Continue V10 semantic reconciliation and independently executable implementation, preserving newer fixes. Revert the unactivated review package or forward-repair it while keeping feature flags false if a regression appears. Hosted rollback is not required by this package because the hosted schema has not been changed.
