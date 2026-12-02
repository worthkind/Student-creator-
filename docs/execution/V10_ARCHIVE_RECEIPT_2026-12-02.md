# V10 archive intake and independent baseline checks

## Provenance and integrity

The supplied `/mnt/data/worthkind-q1-q4-review-v10.zip` is not mounted on this desktop. The actual archive was located at `/home/noirxvii/Downloads/worthkind-q1-q4-review-v10.zip`; its three numbered Downloads copies have the same digest. Do not request the package again.

- Archive: 432,309 bytes; SHA-256 `aa1676e303ae36475ddb97fb0a8f1eba0139c49a880f201adda608364aafcd4f`.
- ZIP: 180 entries; CRC validation passed. No duplicate, absolute, traversal or symlink entries were accepted.
- Manifest: all 179 listed files and all ten separate patch digests matched. This proves internal integrity, not independently signed provenance.
- Exact declared base: `d3627327c31d442a1294e89b92c24812022d4c58`.
- All ten incremental patches passed indexed forward/reverse checks in declared order. All 82 supplied preimages and 98 supplied postimages matched.
- Replayed Git tree: `dacc0f86e6a16a2ebd8aac83f0f88d55cea4468b`.
- Pristine archive extraction and replay receipt: parent workspace `outputs/v10-intake-aa1676e3/`. The archive/extraction remain unchanged; local validation corrections are in the separate `replayed-base` directory.

| Order | Patch | SHA-256 |
|---|---|---|
| 1 | worthkind-q1-q4-d362732-review.patch | 27f21e798cfdfcdb533fab70aa003490a8a34d6bf243bc238f237be0493eb3b6 |
| 2 | followup-d362732.patch | 4ebf2a6aeab071bc26cf70318e9899b2a599d56e91c49defa7c0839b5b552ff3 |
| 3 | third-batch.patch | 2d4a79f15b6e574652a3a15479447ed8f6e611ca9e67f0c5944679e474538459 |
| 4 | fourth-batch.patch | edb5d175d1819a317a84d8a465f4fcfa52ec09716330081ae4a4eacb78071e95 |
| 5 | fifth-batch.patch | 893f3c278de7a68c4f4b34628a498f12604f1c98e79f1a6494d3667c49ee3b46 |
| 6 | sixth-batch.patch | 29ff5b4239c549b7c0942523e5d3dd01d3b858bb3a4906ff53be3a1aa0ddb941 |
| 7 | seventh-batch.patch | 056a4723733ae71ea3992fdaaafcf4606abdcedcfc277fe746f422d16798d524 |
| 8 | eighth-batch.patch | f3156ba15c4392ce2151f238c9642dd90fec7d0aef188c1be31549a3e7de3445 |
| 9 | ninth-batch.patch | dc76ca9474be71d5397db902bdaef9b61f94116322629990eaf1e5dd57f51132 |
| 10 | tenth-batch.patch | 281834eefdc4f75afc94326a2185433a7339e4559cb7ff6a92bb28a930a4d73c |

## Baseline execution, not integrated-head certification

Checks below ran on the complete independently replayed V10 source, not only package loaders, and not the newer primary checkout. They do not certify a later merge, production readiness or the claimed 65% inventory.

| Check | Observed result | Local evidence |
|---|---|---|
| Node 22 full `npm test` | 739 passed, zero failed | `/tmp/student-creators-v10-package-unit.log` |
| Locked offline web install, hosted production build with text enabled and finance disabled | Passed; 498 browser artifacts checked for secret boundaries | `/tmp/student-creators-v10-package-build.log` |
| Creator text browser scenario, local port 3101 | One passed: same-key retry, independent review, distinct viewer | `/tmp/student-creators-v10-package-browser.log` |
| Native JVM contracts | Catalog 52, session 29, response recheck 6, account 133, finance 27, text access 20, groups 28; parser 8 and verifier-flow 10 passed | Executed catalog and package native test scripts |
| Android debug app, instrumentation APK compilation and lint | Passed with native account disabled and enabled, cached Gradle 8.14.3, verified Temurin 17, existing SDK 36 | `/tmp/student-creators-v10-package-android.log`, `/tmp/student-creators-v10-package-android-enabled.log` |
| Full dependency-ordered disposable PostgreSQL 18.6 | 14 baseline workflow steps, all 11 V10 migrations/contracts, both isolated native restores passed after the corrections below | `/tmp/student-creators-v10-package-db.log` |

The canonical Gradle 8.11.1 build and synthetic emulator passed earlier CI for `250470ce42f13eff17d2143ba08c49bec03d5694`, not for V10. No V10 device, hosted-provider, real money, deployment or hosted migration acceptance is claimed.

### Failures found and corrected in disposable validation

1. Paid-text fixture combined a mutating checkout initialization and a STABLE read in one SQL expression. The read observed its statement snapshot and rejected initialization. Split the assertions into consecutive statements, retaining both requirements; no production payment gate was weakened.
2. Student-group fixture granted generic platform admin but expected the scoped `content.moderate` capability. First assert denial for unscoped staff, then grant rollback-only synthetic `content_moderator` roles for its moderation cases. Do not widen production privileges to make a fixture pass.
3. Minimal Auth bootstrap lacked `USAGE` on schema `auth`, required by invoker finance helpers. Added that schema-only permission to the disposable harness; no direct Auth table access was granted.
4. Symlinked web dependencies were outside Turbopack's allowed root. A locked offline install inside the replay directory resolved this harness issue. Browser tooling is existing CI-pinned `@playwright/test@1.56.1`; a read-only dependency-reviewer package-risk assessment is `UNKNOWN` because Endor tooling is unavailable, not a risk approval. No production dependency or lockfile was added for it.

## Reconciliation ruling and remaining gates

The newer primary branch `250470ce42f13eff17d2143ba08c49bec03d5694` contains independently tested text reactions/comments, private-storage CI coverage, final draft-session checks and search corrections absent from V10. Three-way comparison found four genuine conflicts: text workspace, create page, creator profile and migration 0023. Auto-merges still require semantic review.

Ruling: use V10's moderated, rights-attested, versioned text domain as canonical rather than install two competing post stores. Preserve the newer branch's engagement, quotas, account isolation and moderation protections through a narrow canonical-domain adapter; retain source commit `250470` for recovery. Cost if wrong: loss of existing proposed engagement behavior or a paid-body disclosure. Those are integration test gates, not acceptable silent regressions.

V10's 65% means 13/20 fixed implementation clusters, not 65% accepted release and not engineering effort. Seven partial clusters remain: general video publishing; test commerce for all paid formats; notifications/delivery; native feed/creator/media; native social/live; native commerce controls; release/device/operations. No numerical advancement is awarded for test counts. All four quarter acceptance gates remain open.

Keep V10 reconciliation local and batch validation; do not trigger more Actions or publish without the applicable credit authorization. No deployment, main merge, hosted database modification, live finance, enrollment or new paid infrastructure.
