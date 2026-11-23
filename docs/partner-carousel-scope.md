# Partner carousel, QR-origin nearby discovery and campaign scope

**PR #69 remains a private draft.** The sticky storefront rail is a presentation of existing campaign/partnership data. The separate nearby directory in `tests/partner-nearby-demo.html` is a synthetic, isolated demonstration only: no Supabase, no partner records, no visitor GPS, no persistence and no production functionality.

## Campaign placement and nearby results are separate

- Platform/master controls campaign activation, creative eligibility, placement, region and audience. A partner's plan or mini-panel must not control campaign placement or inventory.
- The sticky ad carousel is curated/promotional placement. The nearby-partner directory is a separate discovery surface, with independent results and ranking. Nearby discovery does not reorder, activate or alter ads.
- A QR/store origin may be a targeting context for both features in the future, but each has separate eligibility and serving rules. A local campaign/event can be promoted to menus/QR contexts within its approved region only through platform-controlled campaign rules.

## QR-origin location (not visitor GPS)

- For a scanned QR already linked to a store/catalog, resolve the anchor from that store's own saved coordinates. Never prompt for or use the visitor's GPS in this flow.
- An external/non-store QR context must have an explicit location configured by an authorized owner/admin; missing coordinates return no nearby results. Do not infer it from the phone.
- A hosted-store partner inherits coordinates and published catalog link from its verified linked store record and slug; do not ask the partner to duplicate location or catalog URL.
- An external partner without a hosted catalog maintains its own location in its limited, approved profile. The partner may edit only its own external location and permitted ad creative after platform provisioning/approval. It cannot edit store coordinates, status, audience, campaign activation, or other partners.
- The demo uses fictional synthetic coordinates/localities and Haversine straight-line distances only. Real route distance is not implied.

## Data security / privacy design (not implemented)

- Store location columns and external profile location fields are separate. A store-linked partner references a store FK; no duplicated partner coordinates.
- Do not allow broad anonymous table SELECT. A constrained endpoint should return only active, approved, eligible partner cards for a resolved QR origin, derive linked store location/slug server-side, and avoid returning exact coordinates or private address data. Tenant/admin RLS and negative authorization tests are required.
- Prefer coarse venue pins, locality labels and rounded distance in responses. Never persist a visitor location for this flow.
- The draft schema proposal is in `docs/partner-location-schema-proposal.md`; it is deliberately non-executable. No migration has been applied.

## Partner mini-panel / CTA (future)

A future partner mini-panel is ad-only after platform approval. It may edit only its own approved content, image and permitted external destination. It does not expose store ADM, catalog/order/payment/customer controls, other partners, campaign targeting, platform controls or billing beyond its plan flow. A hosted catalog CTA must resolve from the partner's own verified store and published slug; external CTA is separately validated. Do not enable a partner record merely to test the feature.

## Out of scope / gating

No partner account, plan, geolocation permission, live proximity endpoint, QR location configuration, database schema, real location, regional campaign target or production behavior is added by this PR. Before any live rollout: audit schema/RLS, write and independently review a migration, test only in an isolated project, verify exact QR-to-store mapping and publication/approval checks, run authorization-negative tests, deploy a private preview and obtain approval. Keep PR #69 draft/private; do not merge or publish.
