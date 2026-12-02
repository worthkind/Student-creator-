# Q1 private creator upload recovery

Source base: `aed3d63c71a6e20ebbfbc3efda1beca6a5f55f4c`. Revision: the commit containing this document. Roles: implementation engineer, author-side security review, regression QA and handoff. This is not independent review or quarter acceptance.

## Confirmed gap and ruling

The existing service and migration 0016 already supported immutable replacement of an interrupted pre-dispatch upload. The web transport had no restart operation and the creator studio exposed only upload/status controls. A creator could get stuck after an interrupted transfer or a conflicting private file without a supported browser replacement action.

Ruling: expose the existing guarded replacement contract, not a second upload pipeline or automatic provider retry. The browser rereads the active source, matches the exact selected source ID, and requires an explicit restart acknowledgement before clearing its selection. Old private records/bytes remain retained under the existing retention workflow. A creator deliberately chooses a file for a new upload afterwards. Cost: this restarts the transfer from the beginning; it is not byte-range resume and does not recover uncertain Mux dispatch by replaying it.

## Wired behavior and security boundary

- `hosted-creator-client.mjs` maps `mediaSourceRestart` to the existing same-origin authenticated endpoint. Actor identity is not accepted in its JSON body; lesson/source IDs are validated.
- `hosted-media-source.mjs` normalizes known source/provider states and projects no object paths, digests or credentials. Only explicit null provider state with reserved/rejected/review source state offers replacement. Client-supplied eligibility booleans are ignored. This hint is not authorization: the existing database checks current creator eligibility, ownership, editable content, no active lease, no Mux reservation/provider upload and an unsuperseded source under locks.
- The studio keeps file/status state after an error or unconfirmed restart, locks overlapping actions and only clears the selection after `restarted:true`. A fresh source mismatch, queue lease or provider state prevents a browser restart attempt. A later database race can still deny with 409; no automatic replay is added.
- Previously queued/processing/provider-uncertain work remains status-only here. Signed private Storage uploads retain actor/content/source-bound destinations, no bearer forwarding, no upsert and exact-byte worker scanning before Mux dispatch. A queued upload is not a published or verified video.
- Existing account-keyed studio remounts continue to clear prior upload/file controls before a new account's data arrives. No new client identity/session implementation was introduced.
- No database migration, provider credential change, new dependency, public endpoint or interface redesign is needed. Existing migration 0016 is a prerequisite, not assumed hosted-installed acceptance.

## Evidence

Local logs are in the parent workspace `outputs/v10-validation-2026-12-02/`.

| Check | Observed result and scope |
| --- | --- |
| New transport/recovery unit cases | Three failed before implementation: unknown operation and missing recovery normalization/orchestration. Then all targeted cases passed, including stale source, queued/leased/provider states, malformed replies and exactly one unconfirmed restart attempt. |
| `npm test` | 778 passed, zero failed, including the final full-source rerun (`media-recovery-final-unit.log`). |
| Production/private-media web build | Passed, with 512 browser artifacts inspected for credential boundaries (`media-recovery-web-build.log`). Production here is an isolated local runtime selection, not a deployment or permission for financial actions. |
| Enabled creator browser suite | 11 passed (`media-recovery-browser.log`): existing text/general-video regressions plus explicit replacement, 503 retention/retry, new private upload after acknowledgement, no replacement of provider-uncertain work and account switching. All API/Storage responses are synthetic browser fixtures, not hosted acceptance. |
| Disabled-feature compatibility | Production build passed with 512 artifacts inspected (`media-recovery-disabled-build.log`); all six existing frontend browser cases passed (`media-recovery-disabled-browser.log`). This local staging/test-UI configuration uses intercepted provider replies, not actual checkout or enrollment. |
| Full local database contract | All 17 workflow steps and both isolated restores passed (`media-recovery-database.log`). Existing SQL proves owner/stale-source and dispatching-source replacement denials. Temporary synthetic PostgreSQL uses private sockets, no TCP and no hosted database. |

The baseline browser tests failed because the replacement control and provider-review guidance did not exist. Initial combined-browser failures after wiring were ambiguous error locators; they are now scoped to the relevant panel, not hidden with weaker product checks. An additional account-switch test initially tried to read a file input after the existing studio remount had removed it; the corrected assertion verifies its absence before new account data. A local test-server launch initially used the repository root instead of the web directory; its terminal startup failure was corrected without a source workaround. These intermediate failures remain in the local log directory and are not counted as passing evidence.

## Remaining gates and forward repair

Q1 remains in progress. No percentage milestone, hosted journey, physical-device acceptance or independent whole-branch approval is implied. The prior independent review attempt stopped at a usage limit without findings; this extension has no fresh independent approval. Remote PR #94 remains separate from this unpublished local batch. No push/Actions, Vercel deployment, main merge, enrollment, hosted schema modification or financial action occurred.

The Supabase connector still denies the Student Creators project and exposes only unrelated Hotel; do not query or substitute that database. Founder account selection is needed for metadata-only reconciliation. Host/provider acceptance still needs suitable scanner capacity and official signatures, real private upload/Mux lifecycle and signed playback, scoped verification and review, email domain/delivery, and separately authorized schema/restore acceptance.

Next independently executable Q1 work includes separating deployment environment, media provider, payment domain and permission to initiate financial actions; the existing layout still selects private/test media from deployment environment. This remains an implementation task, not a reason to redefine Q1 as complete or advance accepted quarters.

Forward repair: withhold the new browser replacement affordance if needed while preserving the server contract, immutable records, current queue leases and uncertain-provider receipts. Do not drop quarantine data, overwrite previous files, force a provider restart or loosen database authorization to make a replacement succeed.
