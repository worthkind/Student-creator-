# Q1 cumulative review: contact isolation and text-only creators

Source base: `68ed336a2dbd3f9db4595c719e8423eee94ad9bd`. Revision: the commit containing this document. Roles: implementation, security/regression QA and independent review by Lovelace. The initial cumulative review found three Important defects; they were not treated as a clean approval or as evidence that Q1 was complete.

## Findings reproduced and corrected

1. Canonical text inherited a weaker social preview predicate after reconciliation removed the former bilateral contact-block override. Paid entitlements did not compensate for the missing block check. Restore the authenticated predicate in proposed 0023: current session, eligible creator, creator view restriction and contact blocks in either direction. Existing anonymous metadata previews, private-body access, paid entitlement expiry, moderation and activation rules remain separate and unchanged.
2. Broadcast reconciliation uses explicit participant/session identities rather than the request actor. Its 0028 authorizer now denies either-direction contact blocks between each participant and creator, in addition to eligibility, current session, view restrictions and durable removal. The host remains authorized; a stored speak/share grant cannot keep a blocked viewer in the permitted participant projection. Existing bounded reconciliation/removal remains the enforcement path; no actual LiveKit disconnection or instantaneous revocation was proved locally.
3. The canonical visible-text helper had no callers in the follow/first-contact path. Proposed 0034 now uses it in the existing follow and message functions. Text-only creators can be followed and, with messaging opt-in, receive an initial message; pre-contact blocking also works. Existing approved-video and campus-seller alternatives, pair/sender locks, quotas, receipts, read ownership and audit behavior remain. Private or unpurchased-only text is not a new way to enumerate or contact a hidden creator.

No new text store, contact API, payment permission or provider adapter was introduced. No hosted migration or activation was performed. These are corrections to reviewed repository proposals: do not overwrite an already-installed migration if later authorized reconciliation discovers different hosted state; prepare a separately reviewed forward repair instead.

## Executed evidence

Parent workspace logs: `outputs/v10-validation-2026-12-02/`; executed on 2026-12-03 Africa/Lagos.

- `contact-review-broadcast-red.log`: the real isolated SQL fixture failed with `Contact-blocked broadcast viewer remains authorized` before the participant-authorizer correction.
- `contact-review-text-red.log`: after the broadcast correction, the entitled paid-text fixture failed with `Contact-blocked paid text body exposed` before restoring the preview predicate.
- `contact-review-creator-red.log`: after both isolation fixes, the text-only fixture reproduced all three lost operations: `CREATOR_UNAVAILABLE`, `CONTACT_UNAVAILABLE` and `RECIPIENT_UNAVAILABLE`. An earlier fixture attempt correctly hit the default-off message-idempotency policy; only the disposable fixture enabled that policy. No application gate was weakened.
- `python3 scripts/test-local-db-contract.py --execute`: all 17 current workflow steps and two isolated restores passed (`contact-review-database.log`). The final schema now reruns canonical engagement, broadcast removal and audience-permission fixtures after 0035 as well as at their initial migration boundaries. Tests use actual synthetic contact-block rows in both directions, free and entitled paid bodies, canonical/profile/engagement reads, text-only follow replay, initial keyed send, pre-contact block, opt-out, hidden/unpurchased creator denial and retained speak/share rows. Private-socket cluster stopped; no hosted data accessed.
- `npm test`: 795 passed, zero failed (`contact-review-unit.log`). The new cases are SQL assertions, not additional Node test counts.
- The latest HTTP/UI source is unchanged from the preceding 68ed336 checkpoint: its recorded build/512-artifact browser credential scan and 12 intercepted creator-browser cases remain prior package evidence, not a newly executed build for this SQL-only correction. Android, worker image, actual provider and physical-device evidence are not refreshed here.

Lovelace (`01a2390d-79c5-71f2-b903-11c67b2cf46a`) first reviewed the cumulative integration through 68ed336 and reported 88 passing targeted Node cases; its initial SQL findings were source-traced. The reproductions above were then executed by the implementation agent. The focused follow-up inspected all three runtime corrections, four SQL fixtures, callers and final-graph workflow additions; it found no remaining Important/Critical issue in that inspected diff and independently reported 42 passing targeted Node cases. It did not execute SQL or independently verify the author's full 17-step/two-restore run. This is scoped independent review, not an exhaustive certification, hosted acceptance or completion of Q1.

## Publication and remaining gates

The seven pre-correction commit/tree objects were uploaded through the existing authorized GitHub connection and matched their local SHAs exactly; no branch reference had advanced at this checkpoint. A previously blocked CLI tree write returned 404, so no missing scope was assumed granted and no workflow history was removed. Publishing the correction still requires a lease-checked fast-forward of the approved review branch and exact-head CI. Both Vercel no-deployment guards remain; no merge or deployment is authorized.

Q1 is still in progress. Actual hosted schema/grants, verification/private upload/Mux/session evidence, official-signature worker capacity, email domain/delivery, provider revocation/restore/device/accessibility acceptance and complete runtime-axis separation are not established by these tests. No delivery percentage or quarter is accepted.

Rollback before an approved installation: revert this correction's commit and rerun its checks. Restoring the older version reintroduces the reproduced block/contact defects and is not permission to activate it. Preserve durable messages, reports, paid entitlements and broadcast removals; never repair this by deleting evidence or weakening payment/visibility rules.
