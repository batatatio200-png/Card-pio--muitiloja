# QR-origin partner discovery — private draft integration

## Source integration now present in this draft branch

- `admin.html` adds an opt-in store-location editor (city, neighborhood and coordinate pair), a QR-pin editor, and a selector to include a configured `origem=<key>` in future table QR URLs. Existing table links remain unchanged when no pin is selected. The existing `loja=<slug>` and `mesa=<n>` generation and printing path remains in use.
- `partner-proximity-client.js` keeps the shared URL parser and RPC adapter; it validates a store slug/origin key, carries `mesa` as context, sends no visitor coordinates, and validates hosted-catalog/external destinations.
- `web.html` and `track.html` now call the narrow public proximity RPC and render a separate nearby-partner list only when the RPC returns approved published results. Existing offer/partner carousel sources and rendering remain separate and unchanged. A missing saved location, missing pin, invalid/unpublished store or empty result leaves the list absent; menu and tracking continue as before.
- The draft SQL owner checks now use `is_store_admin(store_id)` (owner/admin membership) for store and QR location management, and the external-partner owner FK has an index. Linked-store partner locations remain inherited from their store; the external profile owns its own location and approval is restricted to platform-admin functions.

## Still blocked from release

- Main's tracked migration history has no source migration that creates `partner_profiles`. Code search and the current tracked migration tree do not identify the original creation migration; the isolated database only establishes that the table already exists. I did not invent a base schema or alter deployed data. The 077 feature migration remains in `supabase/drafts/` and the tracked migration chain is not reconciled.
- There is no owner-only external-partner portal or platform-admin moderation queue UI in this increment. The SQL draft has narrowly scoped create/update/review functions, but no onboarding/provisioning workflow is connected; no partner account should be accepted or enabled.
- No source migration was applied in this work. Existing isolated-test project state was not modified. Production was not queried or changed, and no real coordinates, partners, campaign cards, orders or payments were created or activated.
- `tests/partner-proximity-integration-preview.html` uses the real shared browser client helper with fictional local RPC responses; it does not load production config or contact Supabase. The harness exists but was not opened/run in a browser. The source UI expects the draft RPCs; a Netlify preview configured against production cannot validate those functions.
- The prior isolated SQL runtime test used synthetic records and rolled back. Its source fixture now adds store-admin authorization checks, but that updated fixture was not rerun against the isolated project; the latest SQL still needs isolated DB validation.
- The current model returns straight-line Haversine distance (rounded) and locality, not road travel distance. Exact coordinate values are private. No browser geolocation is used. Nearby results are independent from the carousel and there is no default activation of partner records.

## Required gates before merge/deploy

1. Find the actual `partner_profiles` creation in database history or the controlled test schema export, add/reconcile a tracked migration without destructive changes, then replay the complete migration chain in a disposable isolated project.
2. Test the changed owner/admin SQL functions, external-owner isolation, platform-only review, ACL/RLS, no exact coordinate/owner leakage, QR pin selection, public RPC filters, and rollback cleanup on that isolated project.
3. Connect an external partner mini-panel and a platform-owner moderation queue without granting linked partners store location or store/order access.
4. Run static checks and an end-to-end browser harness against the isolated project only; verify existing catalog and tracking flows with no location, default store location, explicit pin, and `mesa` links. Test a physical phone separately before claiming mobile verification.
5. Keep the PR draft/private. Do not merge, apply to production, or deploy production until the migration chain, tests, and all checks are independently verified.
