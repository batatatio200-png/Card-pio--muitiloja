from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
SQL=(ROOT/'supabase/drafts/080_partner_ad_applications.draft.sql').read_text()
WEB=(ROOT/'web.html').read_text()
JS=(ROOT/'partner-ad-application.js').read_text()
ADMIN=(ROOT/'platform-admin.html').read_text()
assert "slug!=='tio-batata'" in JS and "p_store_slug:'tio-batata'" in JS
assert "submit_partner_ad_application" in JS and "pending_review" in SQL
assert "GRANT EXECUTE ON FUNCTION public.submit_partner_ad_application" in SQL
assert "p_action NOT IN ('awaiting_payment','payment_confirmed','approved','rejected')" in SQL
assert "p_action='approved' AND status='payment_confirmed'" in SQL
assert "Only the platform owner can review applications" in SQL
assert "Only the platform owner can configure ad positions" in SQL
assert "get_public_partner_ad_slots" in JS and "is_available IS TRUE" in SQL
assert "email" in SQL and "REVOKE ALL ON public.partner_ad_slots,public.partner_ad_applications FROM PUBLIC,anon,authenticated" in SQL
assert "public/" not in SQL and "status='pending_review'" in SQL
assert "The approval ... does not" not in JS
assert "não ativa anúncio" in JS and "Nenhum anúncio foi ativado" in JS
assert "master_partner_ad_inventory" in ADMIN and "master_set_partner_ad_slot" in ADMIN
assert "master_review_partner_ad_application" in ADMIN
print('PASS: Tio Batata-only public intake -> private pending record; public options are available-only; only Master can configure/review; approval requires manual payment transition and this slice never publishes.')
