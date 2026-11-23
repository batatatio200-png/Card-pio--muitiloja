# Partner-location model proposal (historical)

This initial proposal is superseded by [`partner-location-implementation.md`](partner-location-implementation.md). The private PR now contains a test-only migration draft, based on an audit of the isolated Supabase schema. It has not been applied to production and must not be merged or deployed as-is.

The core privacy requirements remain: every nearby query is anchored to a saved store or QR pin, never visitor GPS; hosted catalogs inherit their own store's saved coordinates and slug; external partners store their own coordinates; missing anchors return no results; anonymous callers get only approved public card fields through a narrow RPC, never direct profile-table access.

The current isolated schema has a one-to-one `partner_profiles` row with a required `store_id`, so it cannot represent a standalone external partner without a separate table. The migration keeps those concepts separate. Main's tracked SQL history is missing the source migration that created `partner_profiles`; production rollout is blocked until that schema drift is reconciled and the owner/admin UI plus partner review workflow are implemented and tested.
