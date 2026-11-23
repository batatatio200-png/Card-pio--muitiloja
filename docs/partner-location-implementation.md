# QR-origin partner discovery — test-only increment

## What this increment establishes

- Store coordinates are stored in private `store_locations`, separate from the broadly readable store row.
- A QR can resolve either the store's saved default location (`?loja=<slug>`) or an explicitly saved private pin (`?loja=<slug>&origem=<key>`). `mesa=<n>` is preserved as QR context but never used as a location.
- The public RPC accepts only store slug, optional origin key, radius and result limit. It does not accept visitor coordinates or invoke browser geolocation. A missing/unpublished/unapproved origin or a pin without coordinates returns no results.
- Current `partner_profiles` rows are one-to-one with a store and require `store_id`. They are therefore treated as hosted-catalog listings: partner coordinates inherit from the approved/published store at read time; the destination is derived from that store's published slug.
- Standalone partners are represented separately in `external_partner_profiles`; they have their own saved coordinates, HTTPS destination, owner account, and explicit approval state. Owners can edit their own allowed fields through a narrow function. Any content/location edit returns the profile to pending review and disables it until the platform owner reviews it.
- `get_qr_nearby_partners` returns only explicit public card fields and a rounded distance. It does not return IDs, owner IDs, exact coordinates, store phone/email, orders, or profile rows. Anonymous direct SELECT is revoked on profiles and saved locations. The two audited legacy `get_public_partner_guide` overloads and `get_featured_partner_for_entry` now also require approved profiles and derive hosted catalog paths from the linked store slug.
- Proximity is Haversine straight-line distance in this increment, bounded to 50 km/50 rows; it is not road distance. Advertisements/campaign carousel remains a separate surface.

## Schema audit and migration caveat

The isolated project schema already contains `stores` and `partner_profiles`. `partner_profiles.store_id` is non-null and unique; profile columns include title/category/text/locality/cover/catalog destination/activity, but there is no profile approval field. Main's tracked SQL migrations do not currently contain the table-creation migration for `partner_profiles`. The draft therefore performs a strict preflight and is not safe to release into production until that upstream schema drift is reconciled into the repository.

The migration draft is kept under `supabase/drafts/` and was applied once to the isolated project `ejsiymcevzdxeefptvmq` as `partner_location_proximity_test` (version `20261123001917`) for validation. The production project `ghwzufzxshigdglyqksj` was not queried or changed. This PR must remain draft/private and must not be merged or deployed to production.

## Not included / next integration blocks

- No live partner/customer data, ad campaign, order, payment, real store coordinate or production table was created or changed.
- No admin form is included yet for setting the saved store location, QR pins, external-partner profile, or platform review queue. The narrow owner/admin SQL functions are present for test validation only; no partner gains access to stores/orders/customers.
- Existing QR generators do not yet emit `origem=<key>`; a later UI step must create/print a stable QR URL from the saved pin key and preserve any table parameter.
- Existing storefront/tracking pages still use their current carousel sources; this PR does not wire the proximity RPC into production routes.
- External partner account provisioning/contract and review workflow must be integrated before accepting partners.

## Tests

`tests/partner_location_runtime_lab_rollback.sql` ran successfully in the isolated project; it inserts only fixed, synthetic IDs inside a transaction, checks linked-store inheritance, an external partner's own pin, explicit QR pin resolution, missing/unapproved/unpublished filtering, legacy guide approval/slug behavior, anonymous direct-table denial and owner-only edits, then always rolls back. A follow-up read verified zero synthetic rows remained and anon has no profile-column/table SELECT grant. Never run this script on production.

`tests/partner-proximity-preview.html` is a responsive mock of the QR query contract and slug-derived/external HTTPS destinations; it uses no database credentials. Its public demo data is fictional and not wired into the production routes.
