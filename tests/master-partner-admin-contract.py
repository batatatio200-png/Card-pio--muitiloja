from pathlib import Path
root=Path(__file__).resolve().parents[1]
master=(root/'platform-admin.html').read_text()
store=(root/'admin.html').read_text()
sql=(root/'079_master_partner_administration.draft.sql').read_text()
client=(root/'partner-proximity-client.js').read_text()
# UI separation: store ADM has no partner origin/profile form; control is visible only on Master page.
assert 'masterPartners' in master and 'data-master-section="partners"' in master
assert 'partner_admin_state' in master and 'master_partner_admin_state' in master
for phrase in ('partnerLocationForm','qrOriginForm','internalPartnerForm','externalPartnerForm','photoTeaserForm'):
    assert phrase in master
for forbidden in ('internalPartnerForm','externalPartnerForm','photoTeaserForm','qrOriginForm','partnerLocationForm','partner_feature_enabled'):
    assert forbidden not in store
# One explicit Tio Batata rollout, disabled absent a Master write; no seed/activation.
assert 'is_enabled boolean NOT NULL DEFAULT false' in sql
assert "s.slug='tio-batata' AND f.is_enabled IS TRUE" in sql
assert "s.slug = 'tio-batata'" in sql
assert "WHERE slug='tio-batata' LIMIT 1" in sql
assert 'INSERT INTO public.partner_feature_flags' in sql
assert "VALUES(v_store,coalesce(p_enabled,false),now())" in sql
assert 'INSERT INTO public.partner_feature_flags' not in sql[:sql.index('CREATE OR REPLACE FUNCTION public.master_partner_feature_set')]
# Master checks in every management function; no direct anon/store write grant.
for fn in ('master_partner_admin_state','master_partner_feature_set','master_save_internal_partner','master_delete_internal_partner','master_save_external_partner_profile','master_delete_external_partner_profile','master_save_partner_photo_teaser','master_delete_partner_photo_teaser'):
    assert fn in sql
for message in ('Only the platform owner can access partner administration','Only the platform owner can manage partner','Only the platform owner can change partner'):
    assert message in sql
assert 'REVOKE ALL ON public.partner_feature_flags FROM PUBLIC, anon, authenticated' in sql
assert 'REVOKE ALL ON public.partner_photo_teasers FROM PUBLIC,anon,authenticated' in sql
assert 'USING(public.is_platform_admin()) WITH CHECK(public.is_platform_admin())' in sql
# fixed teaser contains no contact, destination, title or CTA in public RPC and browser shows image only.
near=sql[sql.index('CREATE OR REPLACE FUNCTION public.get_qr_nearby_partners'):sql.index('REVOKE ALL ON FUNCTION public.get_qr_nearby_partners')]
assert "'fixed_teaser'" in near and 't.photo_url AS cover_url' in near
assert 't.destination_url' not in near and 't.phone' not in near and 't.title' not in near
assert "if (item.partner_type === 'fixed_teaser') { grid.append(card); continue; }" in client
assert "image.src = item.cover_url" in client
# Validation and moderation defaults.
assert "p_destination_url !~ '^https://'" in sql
assert 'NOT BETWEEN -90 AND 90' in sql and 'NOT BETWEEN -180 AND 180' in sql
assert "'pending',false,'partner_editable',30" in sql
assert "'pending',false,'partner_editable',30" in sql
assert "approval_status='approved' AND ad_plan='partner_editable'" in sql
assert 'partner_self_register' in sql and 'REVOKE ALL ON FUNCTION public.partner_self_register' in sql
# Order: plan columns and teaser table exist before SQL projection compiles.
assert sql.index('ADD COLUMN IF NOT EXISTS ad_plan') < sql.index('CREATE OR REPLACE FUNCTION public.get_qr_nearby_partners')
assert sql.index('CREATE TABLE public.partner_photo_teasers') < sql.index('CREATE OR REPLACE FUNCTION public.get_qr_nearby_partners')
# Master-only origin procedures are the only origin admin UI; store ADM has not retained old controls.
assert 'qrStoreCity' not in store and 'saveQrOrigin' not in store
print('PASS: Master-only UI boundary, fail-closed Tio Batata rollout, protected RPCs, photo-only teaser projection, validation and migration ordering.')
