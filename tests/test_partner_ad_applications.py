from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
SQL=(ROOT/'supabase/drafts/080_partner_ad_applications.draft.sql').read_text()
WEB=(ROOT/'web.html').read_text()
JS=(ROOT/'partner-ad-application.js').read_text()
ADMIN=(ROOT/'platform-admin.html').read_text()
DOC=(ROOT/'docs/partner-ad-application-slice.md').read_text()
# Pilot and private intake boundary.
assert "slug!=='tio-batata'" in JS and "p_store_slug:'tio-batata'" in JS
assert "submit_partner_ad_application" in JS and "pending_review" in SQL
assert "GRANT EXECUTE ON FUNCTION public.submit_partner_ad_application" in SQL
assert "Only the platform owner can review applications" in SQL
assert "Only the platform owner can configure ad positions" in SQL
assert "REVOKE ALL ON public.partner_ad_slots,public.partner_ad_applications,public.partner_ad_publications FROM PUBLIC,anon,authenticated" in SQL
assert "email" in SQL and "public projection contains approved creative only" in SQL.lower()
assert "metadata->>'mimetype'='image/webp'" in SQL and "partner-ad-pending" in SQL
assert "partner_ad_asset_is_public" in SQL and "partner_ad_applications a JOIN public.partner_ad_publications" in SQL
assert "OR public.partner_ad_asset_is_public(name)" in SQL
assert "5242880" in JS and "createImageBitmap" in JS and "createImageBitmap(f)" in JS
assert "image/svg" not in JS.lower() and "accept:'image/jpeg,image/png,image/webp'" in JS
assert "createSignedUrl" in ADMIN and "Contato privado:" in ADMIN
# Eight independent surfaces/positions; prices are configured by Master and retained on each application.
for key in [*[f'home-featured-{i}' for i in range(1,6)],'nearby-highlight','post-order-highlight','menu-sticky-highlight']:
    assert key in SQL
for key in ["'home-featured-'",'nearby-highlight','post-order-highlight','menu-sticky-highlight']:
    assert key in ADMIN
assert "quoted_price numeric(10,2) NOT NULL" in SQL and "v_price" in SQL
assert "asking_price IS NOT NULL" in SQL and "Set this placement price before opening it for applications" in SQL
assert "partner_ad_one_active_per_slot" in SQL
assert "Selected placement is closed, unpriced, or unavailable" in SQL
assert "master_deactivate_partner_ad" in ADMIN
assert "get_public_partner_ads" in WEB and "slot_type==='featured'" in WEB
assert "priority" in SQL and "get_qr_nearby_partners" in DOC
# Remaining customer surfaces are explicitly called follow-up rather than falsely represented as live.
for req in ['Nearby list:', 'Post-order:', 'Menu:', 'sticky paid partner banner', 'Haversine']:
    assert req.lower() in DOC.lower()
assert "not all have a storefront renderer yet" in DOC
assert "No slot is seeded" in DOC
print('PASS: focused source-contract assertions for isolated priced inventory, private WebP uploads, pending-only applications, Master-only approval/activation and documented surface boundaries.')
