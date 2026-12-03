# Q1 authentication configuration independent of payment activation

Source base: `5dd261c6cff2cb0164ee85182c587a68ecb8f423`. Package revision: the commit containing this document. Roles: implementation engineer, author-side security review and regression QA. No independent review, accepted quarter or percentage is implied.

## Confirmed defect and ruling

The dedicated Supabase configuration reader classified production as usable only when the Paystack test flag was not true, and staging as usable only when the real-payment flag was exactly false. Consequently the actual invitation-bound sign-in route could return 503 before checking the user/session solely because payment configuration changed. Account and identity consumers shared that reader.

Ruling: a credential/configuration reader establishes an approved application runtime and exact project/key roles, not permission to initiate financial actions. Production environment or explicit staging approval now supplies that runtime gate independently of both payment flags. Preserve hosted mode, the exact existing project, disabled public registration, aliases/conflict checks, project-bound URLs, public/server credential separation and all consumer-specific authorization. Cost: payment flags can no longer be used as an undocumented global kill switch for authentication or nonfinancial callbacks. Use the relevant auth/media/worker gates instead. Financial preflight and action approval gates are unchanged.

This is a root-cause fix in the shared configuration reader, not a new auth adapter, new project or simulated login. No provider key, SDK, route, session format, invitation policy, approval flag or hosted setting changed. Supabase's current [session guidance](https://supabase.com/docs/guides/auth/sessions) and [changelog](https://supabase.com/changelog.md) were checked; no SDK upgrade or hosted migration is part of this package.

## Actual contract and verification

The existing `/api/hosted-auth/sign-in` contract remains same-origin POST with configured pilot/admin email and password. Runtime composition still requires explicit hosted-auth/email gates, disabled public signup confirmation, one pilot seat, private invitation secret/pepper and exact approved origin. Sign-in retains bounded durable admission, safe Auth settings, provider credential verification, confirmed nonanonymous user and a current matching session before returning an access token. Refresh remains Secure/HttpOnly/SameSite=Strict; no refresh or service token is exposed in JSON.

New synthetic integration tests call the real route factory, credential reader, Auth provider and current-session adapter through an explicitly injected HTTP fixture. They check the precise settings/token/user/session sequence under production with test payments both on and off while real payments remain disabled. They deny revoked sessions, unsafe signup settings, missing invitation gates and privileged public keys. The fixture permits only the existing Supabase origin and never sends a provider request to Paystack or a real service.

The configuration matrix covers production and approved staging across absent/false/true test and real-payment flags, plus wrong project, local mode, unapproved staging and public registration denials. Existing content and Mux tests had treated the real-payment switch as a global reader gate. Those expectations were replaced with explicit nonfinancial boundary tests: anonymous drafts still get 401, catalog reads still use only public credentials, valid signed Mux deliveries reach only the durable inbox, and tampered signatures never write. Financial approval/preflight regressions remain unchanged.

## Local evidence

Parent workspace logs: `outputs/v10-validation-2026-12-02/`.

- RED: `node --test packages/hosted-core/test/auth-payment-separation.test.mjs` failed all three new cases before the fix (`auth-payment-separation-red.log`). The valid route returned 503 instead of 200; revoked-session handling was masked by that configuration failure.
- Targeted Auth/configuration/financial preflight/runtime checks: 31 passed (`auth-payment-separation-targeted.log`). Updated content/Mux/configuration consumers: 21 passed (`auth-payment-separation-consumers.log`). A first catalog fixture omitted its required course query; that 400 was corrected in the test input, not with a product workaround.
- `npm test`: 783 passed, zero failed (`auth-payment-separation-final-unit.log`). The earlier 781-case run with two obsolete coupling expectations is retained separately; it is not passing evidence.
- `APP_DATA_MODE=hosted STUDENT_CREATORS_ENVIRONMENT=production STUDENT_CREATORS_PAYSTACK_TEST_ENABLED=true STUDENT_CREATORS_REAL_PAYMENT_ENABLED=false npm run build --prefix apps/web`, with existing creator/general-media gates enabled for synthetic UI checks: passed; 512 browser artifacts inspected (`auth-payment-separation-build.log`).
- The existing 11 creator text/general-media/recovery browser cases passed against the resulting isolated localhost build (`auth-payment-separation-browser.log`). API/Storage fixtures are synthetic, not provider acceptance. Local test servers were stopped afterwards.
- No SQL, native or worker-image source changed. The 5dd261c database/two-restore, disabled-feature browser and scanner-image records are historical evidence, not newly executed on this revision. No fresh Android/device/host/provider acceptance or exact-head GitHub CI exists.

## Remaining scope and safety

This does not complete all runtime-mode work: media selection still derives from deployment environment; the social, LiveKit and governance adapters retain separate legacy payment-flag coupling; payment-domain isolation and explicit financial-action configuration still require implementation and evidence. Do not call this full four-axis separation or advance Q1 acceptance.

The latest Supabase tool calls returned `Unknown tool` after the founder reported one connected account. Earlier Hotel-only visibility/target denial is historical, not proof of the new connection's owner or permissions. Browser control is disabled, so connection details could not be inspected. Do not query or substitute Hotel, request secrets or create a replacement project. Metadata reconciliation remains unresolved.

Independent whole-branch review is still outstanding: the last reviewer stopped at a usage limit without findings. No push/Actions, Vercel deployment, main merge, enrollment, hosted SQL/configuration mutation or real charge/refund/payout occurred. Q1 remains in progress. Suitable worker capacity, official scanner signatures, real private upload/Mux/verification/playback, email-domain delivery, exact-head CI and authorized restore/device evidence remain separate acceptance gates.

Forward repair: disable the affected auth/media consumer using its explicit feature gate if necessary; preserve sessions, durable queues, quarantine and uncertain-provider receipts. Do not use payment activation as an auth rollback mechanism or weaken project/key/session checks to restore availability.
