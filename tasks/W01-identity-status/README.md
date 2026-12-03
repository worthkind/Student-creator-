# Owner-private persistent identity status

Additive Week 1 slice; not deployed. Requires the existing session guard, private identity upload table and owner verification requests. No document bytes, paths, digests, scanner versions or reviewer identity are exposed.

`public.my_private_identity_status()` accepts no parameters. Only authenticated sessions may execute it, and the existing database current-session predicate is checked inside the security-definer boundary. It returns at most 20 own request IDs and nullable evidence states, ordered by creation time and ID. Both request owner and evidence owner must match. Direct private table grants remain revoked; service_role cannot call this owner endpoint.

The existing `GET /api/account/state` uses the same verified user bearer for this RPC only when `STUDENT_CREATORS_IDENTITY_STATUS_ENABLED=true`. The flag defaults off to preserve the existing deployed contract until the forward migration is reviewed/applied. Enabled mode requires a complete, unique, owner-request-matched result; failure returns `ACCOUNT_UNAVAILABLE`, never a fabricated empty/no-evidence state. No client actor input is added. Existing response fields remain compatible; `requests[].evidenceState` is additive.

The verification UI now distinguishes reserved uploads, quarantine, clean-awaiting-review, blocked and inconclusive evidence, terminal decisions and request expiry. A clean scan never grants creator access. Confirmed received evidence is not offered as a fresh upload after state reload. Reserved state permits only the existing server's immutable exact-file retry contract; it does not authorize replacement. Filename/receipt state is scoped to the current actor and form elements remount on account change. Request expiration is labeled separately from verification eligibility duration.

## Validation

```
node --test apps/web/lib/identity-review-state.test.mjs apps/web/lib/hosted-production-integration.test.mjs
bash tasks/W01-identity-status/test-owner-status.sh
npm test
npm run build --prefix apps/web
```

The isolated PostgreSQL harness uses existing real migration functions and synthetic Auth/session rows in its owned network-disabled disposable container. It checks cross-account isolation, mismatched evidence ownership, all scan states, revoked/foreign/malformed sessions, selected output shape, no broadened privileges and the stable 20-row bound. CI registers the SQL test after the session-aware RLS contract. The browser fixture in `hosted-frontend.spec.mjs` checks reload/scan-state UI only; it is not a hosted provider test.

Before activation, require exact integration CI, reviewed installed-schema reconciliation and hosted owner/cross-account/revoked-session evidence. Private document review, evidence supersession, provider scanner freshness and real eligibility acceptance remain separate unresolved gates. Roll back the feature flag to stop the new RPC read without dropping data or relaxing RLS. Preserve the additive migration and audit history for forward repair.
