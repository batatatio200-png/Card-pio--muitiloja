from pathlib import Path
ROOT=Path(__file__).resolve().parent
SQL=(ROOT/'vertical-license-migration.sql').read_text()
MASTER=(ROOT/'regional-master-current.html').read_text()
REGIONAL=(ROOT/'regional-client.html').read_text()
CLIENT=(ROOT/'client-marketing-live.html').read_text()
NAV=(ROOT/'owner-workspace.js').read_text()
UP=(ROOT/'store-upgrades.html').read_text()
HUB=(ROOT/'store-workspace.html').read_text()
# Each branch permission is stored at package and immutable grant level; new defaults preserve old catalog access.
assert "ADD COLUMN IF NOT EXISTS business_models text[] NOT NULL DEFAULT ARRAY['catalog']::text[]" in SQL
assert "p_business_model=ANY(v_grant.business_models)" in SQL
assert "p_business_model=ANY(v_root.business_models)" in SQL
assert "p_business_models <@ v_parent.business_models" in SQL
assert "UPDATE public.regional_master_grants SET business_models=p_business_models" not in SQL # child grants are inserted with validated branch set, not updated after generic RPC
assert "'business_models',p_business_models" in SQL
# Old endpoints cannot bypass new branch restrictions.
assert "RETURN public.regional_master_create_store_with_business_model(\n    p_grant_id,'catalog'" in SQL
assert "RETURN public.client_create_partner_store_grant_with_business_models(p_parent_grant_id,p_email,p_store_license_quota,ARRAY['catalog']::text[])" in SQL
# UI selects individual business models, preserves existing marketing controls and labels access honestly.
for s in ['packageModelCatalog','packageModelSalon','packageModelHospitality','owner_save_regional_package_with_business_models','owner_create_regional_grant_from_package_with_business_models']:
 assert s in MASTER,s
for s in ['get_regional_master_scope_with_business_models','regional_master_create_store_with_business_model','id="businessModel"']:
 assert s in REGIONAL,s
for s in ['client_create_partner_store_grant_with_business_models','client_list_partner_store_grants_with_business_models','data-child-model']:
 assert s in CLIENT,s
# Shared authenticated store selector/menu plus branch-aware central dashboard, honest priced offers and gated ad placement.
for s in ['store_members','logo_path',"rpc('is_platform_admin')",'owner-workspace.js']:
 assert s in NAV or s in HUB,s
for s in ['get_public_partner_ad_slots','PartnerAdApplication.init','Não há pacote comercial com preço público publicado','partner-ad-application.js']:
 assert s in UP,s
for s in ['store-workspace.html','store-upgrades.html','platform-admin.html','regional-master-admin.html']:
 assert s in HUB or s in NAV,s
print('Regional vertical licenses + owner workspace source contract: PASS')
