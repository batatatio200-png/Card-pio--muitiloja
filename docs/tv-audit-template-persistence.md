# TV ready templates — security and persistence audit (WIP)

**Scope:** inspect PR #39 against `main` at `e4d87f0ae1a112bdea52c6c1bfada40d28f28c3b`. No production write, schema change, order, payment, pairing, playlist, or setting change was performed.

## Current state / PR #39

PR #39 (`41d49fe369ae072a8bc3db763839987988147a16`) adds an ADM-only visual lab in `admin.html`. It provides a welcome preset and two mock presets (new order / order ready), fields for title, text, badge, and logo URL, plus a preview. The inline script only changes DOM values; there is no save handler or TV/player integration. Its warning accurately states that nothing is persisted or sent to a TV. The logo is taken from `currentStore.logo_path` unless a user enters an override; the preview accepts HTTP(S) URLs. The PR modifies only admin.html (18 additions, 1 deletion); no migration, TV player, or server-side event change.

This is a safe visual prototype, not a finished template feature. Keep it labelled WIP until the following integration and testing are completed.

## Existing interfaces inspected

- ADM loads and upserts `store_tv_settings` by `currentStore.id`; the existing save object includes orientation, content source, durations, audio, and weather. Do not repurpose or replace this save path to persist templates: an unrelated write could overwrite TV configuration.
- Existing public player resolves the published store by slug, reads its `store_tv_settings`, then selects either the existing custom playlist or storefront cards/products. It polls `get_tv_order_notifications(p_store_slug)` every 10 seconds when `show_order_notifications` is enabled. The RPC yields only order number, status, and updated timestamp for recent `new`/`ready` orders; it is SECURITY DEFINER with an empty search_path and currently executable by anon and authenticated.
- Store logo is already public data on the store row (`logo_path`). It is displayed on the screen. A template should inherit this per-store logo by default; avoid allowing a user-supplied arbitrary URL override in the final persisted feature unless there is a vetted reason. Never interpolate user text as HTML; render with `textContent`.
- Live Supabase schema inspection (read-only) confirms RLS is enabled on `store_tv_settings`, `store_tv_playlist_items`, `store_tv_terminals`, and `stores`. Policies found: settings and playlist items have authenticated `ALL` policies constrained by `is_store_admin(store_id)` and an approved-store check; settings have anon/authenticated public SELECT for published stores, playlist items public SELECT for published+approved stores. Terminal rows have authenticated admin SELECT only. `stores` has member/admin/public policies. The mismatch in published/approval predicates is pre-existing and must not be broadened as part of templates.
- Existing `get_tv_order_notifications` is a security-definer public RPC, but its existing result is minimal. Template integration must not expand its payload to customer name, phone, notes, or address.

## Safe persistence proposal (not applied)

Use a **new, separate per-store template configuration** rather than storing draft controls in localStorage or overloading the playlist. Recommended shape: one row per `store_id` (FK, unique/primary key), schema version, `welcome`, `new_order`, and `order_ready` JSON objects with allowlisted fields only (`template_key`, bounded title/subtitle/badge, bounded hex accent color, enabled flag), and `updated_at`. No order/customer data, arbitrary HTML/CSS, script, URL, media embed, or arbitrary brand/logo URL. For welcome, the player obtains logo from that store's existing `stores.logo_path`. For event templates the server response remains the existing minimal order-number/status feed.

RLS must be explicit and tested before applying any DDL: authenticated admins can read/write only their own approved store row via `is_store_admin(store_id)` plus approved-store check; public TV can read only the minimal display config for a published, approved store. If the public SELECT policy would expose drafts, add `is_published` or otherwise separate the public-safe active config from drafts. Public and admin use distinct policies; no `service_role` in browser. Keep payload validation/allowlists server-side as well as in the ADM. Create migration only after verifying actual table/function names, policies, function grants and app behavior in a non-production fixture/branch.

Player behavior should be opt-in: defaults disabled and existing TV unchanged. Keep templates in their own display overlay, independent of playlist ordering, content source, audio, weather, orientation, pairing, terminal/license state, and configured durations. Add a deduped event-transition state machine so 10-second polling cannot retrigger the same order; auto-dismiss without changing playlist or terminal pairing. A *new order* and *ready* state must each have their own predefined layout and only show the minimal order number. Do not represent these as playlist items, which would persist fake order content.

## Work required before a feature PR is ready to test

1. Build pure renderer/validator functions and unit tests with fictional fixtures; assert allowlisted template IDs, bounds, safe colors, inherited store logo, literal text rendering, and unknown/invalid fields rejected.
2. Add an ADM adapter with isolated update of the new table and store-id predicate; test changing store A cannot load/save store B, failed writes leave visible form values and existing settings untouched, and no default write occurs on page load.
3. Add a TV player adapter with mock settings and fake RPC responses; test opt-in/off, duplicate polling, status transition, expiry, no customer fields, and no changes to playlist/timing/audio/location/terminal code paths.
4. Add a migration proposal with separate admin/public RLS, verify grants and constraints read-only against the schema, then apply only to disposable Supabase branch or local fixture after confirming isolation. Do not apply to production in this workstream.
5. Test ADM widths at 320/375/700/desktop, screen landscape and portrait, keyboard labels/focus/reduced motion; run HTML/JS syntax and mocked browser checks. Then test a private Netlify PR deploy using isolated fixtures, never production writes.
6. Manually validate with two devices only after a safe isolated environment is available; no real orders or payments.

## Limits of this audit

This was code/schema/policy inspection only. No Netlify API deployment record was available during the audit; a preview/deploy was not verified. There is no end-to-end two-device/template event test, no template persistence, no test migration, and no new feature commit. Do not describe the feature as implemented or deployed. PR #39 itself remains a local-only WIP and is not a source of persistent settings or live order notifications.
