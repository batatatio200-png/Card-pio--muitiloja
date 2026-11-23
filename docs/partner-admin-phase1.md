# Partner administration in the Master panel — phase 1

This private change adds partner-profile administration only inside `platform-admin.html` (Painel Mestre). It removes partner-origin/location management from the store ADM. The schema file is a **draft migration** and was not applied to production or to a test project in this task.

## Included in this slice

- Master-only RPC authorization and RLS for saved Tio Batata location/QR origins, store-linked listings, external listings and prospect photo teasers. Normal store users and anonymous visitors cannot mutate these records; management RPCs check the existing `is_platform_admin()` role server-side.
- Rollout is scoped to the literal store slug `tio-batata`. The feature flag table has no seed row and defaults disabled. Public proximity lookup fails closed until the Master opts in. Enabling is blocked until real Tio Batata coordinates are entered; no location, profile or partner is fabricated or seeded.
- Painel Mestre can save location/QR pins, create/edit/delete partner listings, set pending/approved/suspended, activate only approved listings, and manage a prospect teaser. Internal profiles derive name/slug/location from the linked published store and saved store location; store ADM does not receive partner tools.
- External profile input validates coordinates and HTTPS destination/image. New partner profile registration, if later opened, starts pending/inactive. This phase does not grant the self-registration RPC.
- A prospect teaser is a separate photo-only record: the public proximity RPC sends an image but no name, contact, destination, CTA or click-through. Master controls it. It is not yet an accepted/active partner.
- The editable-plan API is limited to approved own profiles and promotion/duration fields, but a partner dashboard/account invite is not included; Master remains the only usable partner-profile editor in this phase. No billing/pricing was introduced.

## Requirements preserved for follow-up

1. **Accepted prospect onboarding:** a secure single-use invitation bound to the pre-created prospect; the partner completes their own profile and receives access to a partner-only dashboard scoped to their own ad. They cannot see other partners, store catalog/orders or Painel Mestre. Completion stays pending until Master approval/activation. The fixed photo teaser is separate and never reveals contact/CTA.
2. **Editable ad plan:** after approval, partner can select/change only allowed promotional content and a configurable display duration. They cannot modify Master-curated exposure, featured position or tier.
3. **Fixed photo teaser:** controlled by Master and image-only. If accepted, Master creates/converts the real profile and chooses approved/editable plan; no partner CTA is shown in the teaser.
4. **Carousel scheduler (not implemented in this PR):** allow multiple partner banners; Master selects up to five ranked featured partners to appear first. Remaining approved/active partner banners rotate randomly. A Master-tier partner gets boosted recurrence after roughly 2–3 ordinary partner banners and a longer configurable display duration. Exact dwell, recurrence and pricing are TBD; this change intentionally does not invent values or add charging. Only approved/active creatives may rotate; the fixed prospect teaser remains photo-only.

## Validation and safety

Run `python3 tests/master-partner-admin-contract.py`. This is a focused static source-contract test for UI separation, Tio-only fail-closed gating, Master-only RPC checks, HTTPS/coordinate validation, teaser projection and migration ordering. It is not a Supabase runtime/RLS test. No synthetic or production records were created. The draft migration must be executed and authorization-tested on the isolated test project before any production apply. Production remains unchanged, and Tio Batata remains off until genuine coordinates are entered in the Master page and the owner explicitly toggles the pilot.
