# Q1 creator journey checkpoint — 2026-11-29

Q1 remains in progress. This package corrects the creator experience and records actual provider setup; it does not accept the complete verified upload/publish/watch journey.

## Implemented

- Local home uses the available full content width, with one global search entry, Latest/Following/Videos/Free to watch filters and Shorts in navigation.
- Removed duplicate home search, course rail, course metadata links on feed cards, Notes/Assignments feed tabs and the repeated account/campus rail.
- Local search presents creator-content results with optional campus context. Existing course/topic query parameters remain supported for compatibility, without the course-directory form.
- Registration copy describes broad original content and private eligibility review. Eligibility and moderation rules remain server-enforced.
- Corrected dark-mode empty-feed and registration-panel surfaces and restored accent colors for primary actions in both appearance modes.
- Preserved empty feed truthfulness: no generated students, posts, views or earnings were inserted.
- Provider settings, missing dependencies and founder actions are in `PROVIDER_CONNECTION_CHECKPOINT_2026-11-29.md`.

## Verified locally

- `npm test`: 606 passed, zero failed.
- `node --test packages/hosted-core/test/review-branch-deployment.test.mjs`: passed after adding the new review-branch suppression rule.
- `npx playwright test e2e/local-alpha.spec.mjs --grep 'frontend revamp' --workers=1 --reporter=line --timeout=90000` from `apps/web`: passed in 9.1 seconds. Covers global search, absence of duplicate feed controls, navigation, theme persistence and viewport widths 320/360/390/768/1280. The first cold-development-server attempt exceeded the default 30-second overall test timeout; no assertion failed before that timeout.
- `npm run build --prefix apps/web`: passed; browser credential-boundary scan inspected 437 artifacts.
- `git diff --check`: passed.
- Browser inspection of the running local home confirms the former white-on-white empty card is readable in dark appearance.

These local checks do not exercise hosted provider credentials or establish Android/device acceptance.

## GitHub publication contract

The existing CLI token has `repo`, `read:org` and `gist`, without `workflow`. The source branch includes proposed workflow additions. Preserve its commits and publish a new `codex/q1-creator-journey` review commit based directly on the current canonical main, with application/tests/docs unchanged and `.github/workflows` exactly as on main. No workflow permission is needed for an application-only change. Keep the pending workflow additions on the source branch for later review; do not claim the new PostgreSQL onboarding/status checks run in remote CI until the workflow includes them.

Both supported Vercel configuration roots explicitly suppress Git deployment for the new branch and the original identity-foundations branch. Other branches retain their prior behavior. Verify remote checks at the actual proposed commit and inspect Vercel for branch-specific deployment activity after pushing. Do not merge the PR or deploy as part of publication.

## Remaining Q1 acceptance

Hosted invited onboarding is not installed. Migration definition/checksum reconciliation, scoped human review/evidence replacement, suitable scanner capacity/private host access, provider-backed safe media dispatch, signed playback/revocation and two-account acceptance remain required. A course-linked backend still underlies the local feed/search; broader creator-post work on `codex/creator-infrastructure` must be reconciled rather than recreated or claimed complete by changing labels.

Next integrate the reviewed modular infrastructure and existing creator-post implementation without overwriting PRs #91/#92, resolve migration sequencing, and complete the missing identity/media slices. Keep Q2–Q4 queued until Q1 is accepted against its full gate.

## Repair

UI changes are reversible through Git; no database migration is applied by this package. Reverting the UI does not revoke provider keys or undo Vercel environment edits. Provider repair is described in the connection checkpoint. Keep review-branch deployment suppression while repairing the branch.
