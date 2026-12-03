# Q1 independent media runtime selection

Source base: `1e568b9a914a23ff5c9b91126cccfe075751798f`. Revision: the commit containing this document. Roles: implementation, author-side security review, regression QA and operational handoff. This is not independent approval, hosted acceptance or a completed quarter.

## Requirement and ruling

The studio, Mux route and Mux event worker previously selected test versus normal/private assets from `STUDENT_CREATORS_ENVIRONMENT`; private quarantine also required the literal production label. That prevented approved staging from exercising the real private media contract independently of deployment or payment settings.

Ruling: add one shared, provider-neutral media selector and wire every existing Mux selection boundary to it. Preserve existing routes, domain-specific RPCs, signatures, current-session/owner checks, immutable quarantine, provider feature/policy flags and snapshot validation. Do not introduce another upload/provider implementation or infer financial permission from a media mode. Cost: explicit invalid or contradictory configuration fails closed; operators must coordinate flags and pending work before a separately approved mode switch.

## Configuration contract

`STUDENT_CREATORS_MEDIA_MODE` is server-only and accepts exactly:

| Value | Existing behavior selected |
| --- | --- |
| `private` | Normal Mux assets (`test:false`), private source quarantine, exact-byte worker scanning, live-domain Mux RPCs and signed playback. “Private” does not activate payments, student enrollment, publication or unreviewed content. |
| `test` | The existing explicitly enabled Mux test-asset pipeline and test-domain RPCs. It is labeled as test in the studio; it is not real-provider acceptance or an isolated working test checkout. |
| `disabled` | No test fallback: source/upload/playback/thumbnail routes deny with existing unavailable responses and enabled media-worker factories reject composition. The studio renders an unavailable notice rather than an upload form. Existing metadata and durable evidence are not deleted. |

An absent variable preserves legacy behavior: production label selects private media, other labels select test. This compatibility fallback is not a newly configured independent mode. An explicit empty/null/unrecognized value throws `INVALID_MEDIA_MODE`, not a permissive fallback; the web build/configuration must be corrected. `.env.example` now explicitly defaults to disabled. No existing secret/environment file was edited.

Selection is not authorization. Private mode still needs `STUDENT_CREATORS_MUX_LIVE_VIDEO_ENABLED=true`, no conflicting enabled Mux test flag, source-policy/upload/worker gates for their respective actions, correct existing project credentials and an approved production/staging runtime. Test mode still needs its existing test-video gate. Scanner freshness, UTC/C, durable leases, digest binding, independent moderation, entitlement expiry and signed-only snapshots remain unchanged. A non-production runtime without explicit staging approval is still denied.

## Wiring and compatibility

- `packages/platform-core/src/media-mode.mjs` contains only the shared selector; it has no provider SDK, credential or local-runtime dependency.
- Root web layout passes its non-sensitive selected string to the existing account provider. The creator studio uses the same private/test upload components and adds only disabled-state guidance; no redesign or fake content was introduced.
- `buildMuxVideoRoute` uses the selected mode for upload, playback and thumbnails. Private direct Mux uploads still return `409 MEDIA_SOURCE_UPLOAD_REQUIRED` before any provider request; a browser cannot obtain the provider PUT URL for normal assets.
- `buildMediaSourceRoute` and `buildMediaSourceWorker` require selected private mode instead of a production label. All source policy, role, ownership, scanner and provider checks remain. Approved staging can now exercise the real contract without pretending to be a production deployment.
- `createMuxWorker` selects its client/store and claim/finish/revoke RPC domain from one derived boolean. Tests confirm staging/private calls only `claim_mux_live_event` and production/test calls only `claim_mux_test_event`. No existing asset or order is converted between domains.
- Mux webhook ingress is deliberately unchanged: signed durable receipts for previously issued provider work must still be accepted while upload/processing configuration is paused. This mode is not a webhook signing-secret switch.
- The existing creator-browser CI job now declares staging plus private media and includes the mode rendering test. No new GitHub run or deployment was started.

## Local verification

Logs: parent workspace `outputs/v10-validation-2026-12-02/`.

- RED: four of five new mode-contract cases failed before implementation (`media-mode-red.log`): missing selector, production-derived routing/worker behavior and failure to honor disabled mode when provider gates were otherwise enabled. Existing policy denials already passed and are not represented as new defects.
- Targeted selector/Mux/quarantine checks: 30 passed (`media-mode-targeted.log`). An initial synthetic source-route fixture omitted its explicit upload-enable gate and correctly received 503; the fixture was corrected without weakening the product gate.
- `npm test`: 788 passed, zero failed (`media-mode-unit.log`). Includes malformed/disabled no-network cases, role/policy denials, private staging, explicit test-domain processing and retained signed/expiry/ownership/source regressions.
- Three hosted web builds passed with 512 browser artifacts inspected each: staging/private, production/test and production/disabled (`media-mode-{private,test,disabled}-build.log`). For synthetic browser checks, existing creator/general-media gates were enabled, test-payment flag true and real-payment flag false. No provider credentials or hosted mutation were used.
- Staging/private: all 12 creator/general-media/replacement/mode browser cases passed. Production/test and production/disabled: the mode-specific browser case passed on each separate build. Total: 14 (`media-mode-{private,test,disabled}-browser.log`). API/Storage replies were intercepted synthetic fixtures, not hosted acceptance. Test servers were stopped.
- The actual worker Dockerfile rebuilt from a restricted context excluding private env/dependency/build files (`media-mode-worker-build.log`). Image `sha256:05c0ccc2034025daf2495573dc74254693a95eb8a65c50b1abf80fdd31aef1fa`, amd64, user `node`. A network-disabled, read-only 512 MiB/one-CPU run passed real ClamAV synthetic clean/match/no-claim smoke, 16 mode/readiness/heartbeat cases and expected missing-heartbeat denial (`media-mode-worker-validation.log`). This is a local source-candidate image, not exact-head CI, ARM64/Oracle acceptance or proof official signatures fit 1 GiB.

No SQL or native source changed. Prior isolated database/two-restore and native records remain historical, not newly executed here. No real Mux upload, signed provider playback or official-signature cloud-capacity evidence is inferred from fixtures.

## Remaining gates and forward repair

Q1 remains in progress. Payment-domain isolation and explicit financial-action configuration are unfinished, and social/LiveKit/governance retain separate legacy payment coupling. Do not call this complete four-axis configuration, enable the disabled legacy test checkout or advance accepted quarters. Independent review and exact proposed-commit CI remain pending; the last reviewer ended at a usage limit without findings.

Before any separately approved runtime rollout, reconcile installed Supabase schema/definitions/grants, select the correct existing provider domain, retain receipts for in-flight work, and coordinate queue flags. Disabling media does not itself alter financial-action permissions; those must stay disabled while delivery is intentionally unavailable. Do not blindly restart uncertain financial/provider work, relabel existing sold assets, drop quarantine evidence or lose old-domain receipts. Restoring an absent mode returns the compatibility selector, not permission to bypass scanner/policy/signature checks.

Supabase connector availability remains unresolved after the last `Unknown tool` result; browser control is disabled. Do not substitute Hotel or request secrets. Worker capacity, official signatures, email domain/delivery, hosted verification/media/provider/restore evidence and device/accessibility acceptance remain separate gates. No hosted configuration, SQL, credentials, enrollment, push/Actions, Vercel deployment, main merge or real financial action occurred.
