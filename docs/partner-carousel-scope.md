# Offer carousel scope and follow-up requirements

**Status: design requirements only for the partner plan/account and nearby discovery.** PR #69 implements a storefront/tracking carousel using only existing active platform banners and active per-store partnership cards. It does not create partner accounts, commercial plans, mini-panel permissions, proximity search, location collection, or regional campaign targeting.

## Platform-controlled placement and campaign

- The platform/master controls whether an ad campaign is active, where it is placed, and its audience/placement rules.
- The storefront's prominent carousel is the campaign placement; active platform banners and active partnership creative already associated with the store may be presented there. Existing records are deduplicated before display.
- A partner's contracted plan/access must not grant control over campaign placement, the platform's banner inventory, store/menu/order operations, or other partners' content.

## Partner mini-panel (future)

A partner who contracts a plan may receive a separate, narrowly scoped mini-panel after platform approval. It may edit only that partner's own carousel creative: offer text, image, and destination link. It must not expose store ADM, platform/master controls, audience targeting, campaign activation/placement, other partners' records, customer/order data, or billing outside the plan-specific flow. Server-side authorization and negative access tests are required before describing or enabling this feature.

## Nearby-partner discovery (separate future client area)

The customer-facing experience should have a separate area for nearby partners based on customer location. It is not the ad carousel and must not silently change carousel campaign selection. Design the location request with explicit permission, a graceful location-denied state, privacy-minimal handling, and clear distinction between nearby discovery results and paid/curated campaign placement. Geographic eligibility and ranking require an architecture/data source and tests; this PR does not implement them.

## Out of scope for PR #69

No plan purchase, partner login/panel, partner permissions, proximity search, geolocation, regional distribution, or campaign targeting is implemented or tested by this PR. The current carousel is a UI presentation layer over the existing data sources only.
