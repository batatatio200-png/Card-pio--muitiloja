# TV reusable media library prototype (lab only)

This is an isolated prototype. It is not wired into `admin.html`, the TV player, or deployed production. It uses the authenticated Supabase session only; it must never use a service-role key in the browser.

## Atomic playlist sequence save

Migration `061_customer_tv_playlist_items_atomic_save.sql` adds `save_customer_tv_playlist_items(account, playlist, items)`. It validates the authenticated account owner and an active TV license, locks the playlist, validates every active asset belongs to the account, then replaces the ordered items in one database transaction. Any validation failure raises and rolls back the whole RPC. The adapter calls the RPC from `savePlaylistItems` rather than issuing reorder updates one by one. Existing `customer_tv_playlist_items` compatibility fields (`item_type=custom`, `image_url` / `video_url`, display duration and order) are populated for the current lab player model.

## Lab tests run

On Supabase lab project `svjrwqwtrkmvkvofbera` only: function migration applied; authenticated synthetic owner saved one item successfully with order 0 and duration 13; changing JWT subject to another user was denied with SQLSTATE 42501; invalid duration 301 was rejected with SQLSTATE 22023 and the previously saved sequence count stayed unchanged. Temporary asset and playlist test rows were removed. Original lab fixtures were preserved. These are isolated lab tests and not proof of production linkage or app integration.

## Security findings / remaining work

- `is_platform_admin()` in the lab still returns true. It is an unsafe placeholder; do not use it as an authorization gate or as evidence of master-admin isolation. This RPC intentionally avoids it.
- Current catalog permissions checked via `has_table_privilege` show anon lacks SELECT on the six `customer_tv_*` tables (and authenticated has SELECT). Public-RLS policies still exist for active player reads, but without anon SELECT grants these policies alone do not expose table rows. Re-check before any player permission changes.
- Production uses separate `store_tv_*` / license tables. No safe cross-link is established, so do not apply this migration or connect this adapter to production.
- Upload bucket policy/configuration, media size enforcement at storage, UI upload and preview, device heartbeat, terminal pairing, bulk assignment, schedules, and operational Android player integration remain unfinished.
