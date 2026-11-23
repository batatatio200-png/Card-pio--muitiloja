# Offer carousel scope and follow-up requirements

**Status: design requirements for future partner plans/accounts and live QR-origin discovery.** PR #69 implements the existing storefront/tracking carousel using existing platform banners and active per-store partnership cards, plus a separate synthetic-only geospatial demo. It does not create partner accounts, commercial plans, mini-panel permissions, a live proximity endpoint, location persistence, or regional campaign targeting.

## Platform-controlled placement and campaign

- The platform/master controls whether an ad campaign is active, where it is placed, and its audience/placement rules.
- The storefront's prominent carousel is the campaign placement; active platform banners and active partnership creative already associated with the store may be presented there. Existing records are deduplicated before display.
- A partner's contracted plan/access must not grant control over campaign placement, the platform's banner inventory, store/menu/order operations, or other partners' content.

## Partner mini-panel (future)

A partner who contracts a plan may receive a separate, narrowly scoped mini-panel after platform approval. It may edit only that partner's own carousel creative: offer text, image, and destination link. It must not expose store ADM, platform/master controls, audience targeting, campaign activation/placement, other partners' records, customer/order data, or billing outside the plan-specific flow. Server-side authorization and negative access tests are required before describing or enabling this feature.

## Partner CTA destination rules (future; not implemented by this PR)

- For a partner who already has a subscribed store/catalog on this platform, the carousel CTA should automatically resolve to that partner's own published catalog/menu using the platform store identity/slug. Do not require the partner to paste an external URL for this case.
- For an external partner without a platform catalog, the CTA should use the external contact/destination URL entered for that creative (for example, WhatsApp or the partner website), subject to URL safety validation.
- These two types must remain distinct in data and editing UX. The partner mini-panel may edit only its own allowed creative/content/image/offer text and external destination where applicable; platform/store-owner approval continues to govern placement/activation.
- This PR uses existing `link_url` values and has not verified a partner-to-store relationship or automatic published-catalog routing. The synthetic test fixtures can demonstrate intended routing, but that is not implementation evidence.

### Synthetic UX fixture routing examples

The synthetic preview fixtures should demonstrate two expected links: a platform partner's CTA resolves from its store slug to that store's published catalog URL; an external partner's CTA uses its entered HTTPS or WhatsApp destination. These are illustrative mock cases only until the real schema exposes a verified partner-to-store relation and published-state routing.

## Nearby-partner discovery (separate future client area)

The customer-facing experience should have a separate area for nearby partners based on the origin of the QR that was scanned, not the visitor's device location. Every QR context (beach kiosk or another establishment) uses the saved location of the place where that QR is read. If the QR is linked to a store/catalog, resolve its anchor from that store's saved coordinates; a non-store QR context must have an explicit authorized location configuration. If no location exists, return no nearby results. Never request or infer visitor GPS in this flow, and do not persist visitor location. The directory is not the ad carousel and must not silently change carousel campaign selection. A local campaign/event may be promoted to menu/QR contexts in its approved area under separate platform-controlled audience rules. The geospatial demo in this PR uses synthetic coordinates and Haversine distances only; it is not a live data source or route-distance calculation.

## Out of scope for PR #69

No plan purchase, partner login/panel, partner permissions, production proximity search, live location use, regional distribution, or campaign targeting is implemented by this PR. Only a synthetic static proximity mock and isolated tests are included; the existing carousel remains a UI layer over its current data sources.

## Regional campaign targeting and ad-only partner panel (future, not implemented)

- An eligible partner first has an active subscription and explicit platform-owner approval. Neither subscribing nor panel access publishes an ad automatically.
- The future partner panel is ad-only: its owner may edit only the partner's own image, title, text/offer, and permitted CTA destination. The partner must never edit campaign activation, subscription/approval status, audiences, regions, or placements.
- The platform owner/master chooses the geographic campaign region and explicitly selects one audience mode: **all eligible stores in that region**, or **only the stores explicitly toggled on**. In targeted mode, stores are opt-in one by one; no implicit expansion to all stores. Enforce the final audience and active/approved state server-side when serving creative, not just in the panel UI.
- A partner that is already a hosted-catalog member receives an automatic CTA to its own published catalog, derived from a verified partner-to-store identity and published state. It cannot substitute another store's slug. An external partner without a hosted catalog may supply its own validated contact or destination URL (such as HTTPS or WhatsApp).
- The advertisement carousel is a platform-curated paid/selected placement; the nearby-partner directory is a separate discovery feature with independent rules and data. Nearby results must not alter campaign audience, ordering, or billing.
- The partner account has no tenant/store ADM, catalog editing, customer, order, payment, other-partner, or platform/Master access. Require server-enforced row/object isolation and negative authorization tests for every forbidden surface before launch.
- No plan, approval workflow, ad-only panel, targeting controls, location support, hosted-catalog routing, or persistence is built by PR #69. `tests/partner-nearby-demo.html` is a static isolated mock using synthetic data and QR-origin selection only; it must not call geolocation, persist a visitor location, or query a production database. The schema/authorization proposal is non-executable and unapplied.
