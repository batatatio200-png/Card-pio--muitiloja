# Partner-location model proposal (draft only — no database migration applied)

## Location anchor / privacy

Nearby discovery is anchored to the QR entry context, not the scanning visitor's GPS. A store/catalog QR resolves its store identity and reads that store's saved coordinates. A non-store QR/promo/event context must have an explicitly configured origin location. If the QR context has no valid location, return no nearby results. Do not call browser geolocation or persist a visitor location. The visitor may choose a different context only through a future explicit UI, never inferred from the device.

Use validated latitude/longitude and locality/city fields for server-side distance calculation. Prefer a deliberately coarse pin appropriate to the venue, round distances returned to clients (for example, 0.1 km), and return locality rather than exact coordinates. Do not expose table-wide anonymous SELECT. A narrowly scoped server endpoint/RPC should return only active, approved public partner card data and rounded distances for a resolved QR context; it must enforce publication/approval and regional eligibility server-side.

## Relationship and update rules

- A hosted-catalog partner references its own existing store by a unique/validated `store_id`. Its location and catalog URL are inherited at read time from that store's saved location and published slug; do not copy coordinates or a URL into a partner row.
- A partner without a hosted catalog is `external` and has its own locality/city and coordinates in its limited partner profile. Its owner may edit only that own external location and allowed creative fields after platform provisioning/approval.
- A partner row linked to a store cannot be reclassified or edit store coordinates via the partner mini-panel. The store owner edits the store location through the store setup flow. The platform owner controls partner provisioning, approval and campaign placement.
- An external QR/event context uses a separately controlled `qr_origins` (or equivalent) record with explicit coordinates or a store reference; it is not supplied by customer GPS. A store-backed QR derives coordinates from the referenced store.
- Construct hosted catalog links from the partner's verified store slug only when that store/catalog is published. External CTA destinations remain separately validated.

## Draft shape (adapt only after schema/RLS audit)

No SQL in this PR should be applied. In a future reviewed migration, add nullable checked coordinates and public locality to the existing store location model; avoid assuming `store_delivery_areas` are a store pin. Add/extend a partner profile model with a constrained `partner_type` (`hosted_store` or `external`), nullable store FK, and nullable own locality/city/coordinate fields. A constraint must require a valid store FK and no duplicated own coordinates for `hosted_store`, and require external profile coordinates (or a deliberately unlisted state) for `external`. Add an explicit QR-origin relation keyed by the QR/store context, where store-backed context inherits from store and external contexts have an owner/admin-configured point. Actual table names and existing relationships must be established against the target schema before writing executable DDL.

RLS must deny anonymous broad table reads and deny partner access to stores, orders, customers, payments, campaigns, and other partner rows. Store owners may update only their own store-location columns through a narrow authorized path. External partners may update only their own profile location and allowed ad creative after owner approval/provisioning. Linked partner profiles must not update inherited store locations. Public results should be exposed only through a constrained endpoint that filters active + approved records, checks the QR context and regional eligibility, derives hosted-store data from the linked store, and omits exact coordinates/private fields. Add positive and negative RLS/grant tests before any rollout.

## Required pre-launch checks

1. Audit current `stores`, partner, QR, publication and RLS schema first; confirm the store slug's published URL rules.
2. Implement migration only after schema review, and apply solely to an isolated test project first; never run on production from this draft.
3. Test both QR-origin modes, missing/invalid coordinates, Haversine/ranking or chosen route metric, changes to an external partner's own location, store location inheritance, unpublished catalog exclusion, and malicious attempts to alter linked store location or read unrelated profiles.
4. Test denied location permission is irrelevant: this flow never requests it. Do not enable records, publish campaigns, or claim live proximity until separately approved, migrated, security-tested, and deployed.
