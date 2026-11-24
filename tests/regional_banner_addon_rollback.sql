-- Transaction-only database exercise. No permanent fixture, invoice or payment.
BEGIN;
DO $$
DECLARE
  v_owner uuid := 'e1333333-0000-4000-8000-000000000001';
  v_plain uuid := 'e1333333-0000-4000-8000-000000000002';
  v_addon uuid := 'e1333333-0000-4000-8000-000000000003';
  v_bundled uuid := 'e1333333-0000-4000-8000-000000000004';
  v_reassign uuid := 'e1333333-0000-4000-8000-000000000005';
  v_pkg_addon uuid; v_pkg_bundle uuid; v_id uuid; v_json jsonb; v_caps text[];
BEGIN
  IF EXISTS (SELECT 1 FROM auth.users WHERE id IN (v_owner,v_plain,v_addon,v_bundled,v_reassign)) THEN
    RAISE EXCEPTION 'Synthetic UUID collision; aborting.';
  END IF;
  INSERT INTO auth.users(id,aud,role,email,email_confirmed_at,created_at,updated_at,raw_app_meta_data,raw_user_meta_data)
  VALUES
   (v_owner,'authenticated','authenticated','banner-test-owner-e133@example.invalid',now(),now(),now(),'{"provider":"email","providers":["email"]}'::jsonb,'{}'::jsonb),
   (v_plain,'authenticated','authenticated','banner-test-plain-e133@example.invalid',now(),now(),now(),'{"provider":"email","providers":["email"]}'::jsonb,'{}'::jsonb),
   (v_addon,'authenticated','authenticated','banner-test-addon-e133@example.invalid',now(),now(),now(),'{"provider":"email","providers":["email"]}'::jsonb,'{}'::jsonb),
   (v_bundled,'authenticated','authenticated','banner-test-bundled-e133@example.invalid',now(),now(),now(),'{"provider":"email","providers":["email"]}'::jsonb,'{}'::jsonb),
   (v_reassign,'authenticated','authenticated','banner-test-reassign-e133@example.invalid',now(),now(),now(),'{"provider":"email","providers":["email"]}'::jsonb,'{}'::jsonb);
  INSERT INTO public.platform_admins(user_id) VALUES(v_owner);
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','e1333333-0000-4000-8000-000000000001',true);
SELECT set_config('request.jwt.claims','{"sub":"e1333333-0000-4000-8000-000000000001","role":"authenticated","email":"banner-test-owner-e133@example.invalid"}',true);
DO $$
DECLARE
 v_pkg_addon uuid; v_pkg_bundle uuid; v_json jsonb; v_grant uuid; v_caps text[]; v_price numeric;
BEGIN
 v_json:=public.owner_save_regional_package_with_banner_addon(
   NULL,'Catálogo básico com banner opcional','',ARRAY['catalog_store']::text[],3,NULL,19.90);
 v_pkg_addon:=(v_json->>'package_id')::uuid;
 IF (v_json->>'store_banner_addon_price')::numeric<>19.90 THEN RAISE EXCEPTION 'FAIL saved add-on price'; END IF;
 BEGIN
   PERFORM public.owner_save_regional_package_with_banner_addon(
     NULL,'Invalid bundle','',ARRAY['catalog_store','store_banner']::text[],1,NULL,5.00);
   RAISE EXCEPTION 'EXPECTED cannot price an already bundled banner module';
 EXCEPTION WHEN OTHERS THEN
   IF SQLERRM='EXPECTED cannot price an already bundled banner module' THEN RAISE; END IF;
 END;
 BEGIN
   PERFORM public.owner_save_regional_package_with_banner_addon(
     NULL,'Invalid fractional price','',ARRAY['catalog_store']::text[],1,NULL,4.999);
   RAISE EXCEPTION 'EXPECTED fractional cents rejection';
 EXCEPTION WHEN OTHERS THEN
   IF SQLERRM='EXPECTED fractional cents rejection' THEN RAISE; END IF;
 END;
 v_json:=public.owner_save_regional_package_with_banner_addon(
   NULL,'Catálogo com banner incluso','',ARRAY['catalog_store','store_banner']::text[],1,NULL,NULL);
 v_pkg_bundle:=(v_json->>'package_id')::uuid;
 v_json:=public.owner_create_regional_grant_from_package_with_banner_addon(
   'banner-test-plain-e133@example.invalid',v_pkg_addon,1,NULL,false,false);
 v_grant:=(v_json->>'grant_id')::uuid;
 IF 'store_banner'=ANY(ARRAY(SELECT jsonb_array_elements_text(v_json->'capabilities'))) OR v_json->'store_banner_addon_price_snapshot'<>'null'::jsonb THEN
   RAISE EXCEPTION 'FAIL base client received optional feature without selection';
 END IF;
 BEGIN
   PERFORM public.owner_create_regional_grant_from_package_with_banner_addon(
     'banner-test-addon-e133@example.invalid',v_pkg_addon,1,NULL,true,false);
   RAISE EXCEPTION 'EXPECTED add-on payment confirmation requirement';
 EXCEPTION WHEN OTHERS THEN
   IF SQLERRM='EXPECTED add-on payment confirmation requirement' THEN RAISE; END IF;
 END;
 v_json:=public.owner_create_regional_grant_from_package_with_banner_addon(
   'banner-test-addon-e133@example.invalid',v_pkg_addon,1,NULL,true,true);
 IF NOT ('store_banner'=ANY(ARRAY(SELECT jsonb_array_elements_text(v_json->'capabilities'))))
   OR (v_json->>'store_banner_addon_price_snapshot')::numeric<>19.90 OR v_json->>'status'<>'pending_payment' THEN
   RAISE EXCEPTION 'FAIL selected add-on was not granted and snapshotted';
 END IF;
 v_json:=public.owner_list_regional_grants_with_banner_addon();
 IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_json) x WHERE x->>'email'='banner-test-addon-e133@example.invalid'
   AND x->'store_banner_addon_paid_at'<>'null'::jsonb
   AND x->>'store_banner_addon_paid_by'='e1333333-0000-4000-8000-000000000001') THEN
   RAISE EXCEPTION 'FAIL manual add-on receipt audit snapshot';
 END IF;
 v_json:=public.owner_save_regional_package_with_banner_addon(
   v_pkg_addon,'Catálogo básico com banner opcional','',ARRAY['catalog_store']::text[],3,NULL,29.90);
 v_json:=public.owner_list_regional_grants_with_banner_addon();
 IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_json) x WHERE x->>'email'='banner-test-addon-e133@example.invalid' AND (x->>'store_banner_addon_price_snapshot')::numeric=19.90) THEN
   RAISE EXCEPTION 'FAIL existing client price snapshot changed after template edit';
 END IF;
 v_json:=public.owner_create_regional_grant_from_package_with_banner_addon(
   'banner-test-bundled-e133@example.invalid',v_pkg_bundle,1,NULL,false,false);
 IF NOT ('store_banner'=ANY(ARRAY(SELECT jsonb_array_elements_text(v_json->'capabilities'))))
   OR v_json->'store_banner_addon_price_snapshot'<>'null'::jsonb THEN
   RAISE EXCEPTION 'FAIL bundled module semantics';
 END IF;
 v_json:=public.owner_create_regional_grant_from_package_with_banner_addon(
   'banner-test-reassign-e133@example.invalid',v_pkg_addon,1,NULL,false,false);
 v_grant:=(v_json->>'grant_id')::uuid;
 v_json:=public.owner_assign_regional_package_with_banner_addon(v_grant,v_pkg_addon,1,NULL,true,true);
 IF NOT ('store_banner'=ANY(ARRAY(SELECT jsonb_array_elements_text(v_json->'capabilities'))))
   OR (v_json->>'store_banner_addon_price_snapshot')::numeric<>29.90 THEN
   RAISE EXCEPTION 'FAIL reassignment did not activate and snapshot add-on';
 END IF;
 v_json:=public.owner_assign_regional_package(v_grant,v_pkg_bundle,1,NULL);
 v_json:=public.owner_list_regional_grants_with_banner_addon();
 IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_json) x WHERE x->>'id'=v_grant::text
    AND x->'store_banner_addon_price_snapshot'='null'::jsonb
    AND x->'capabilities' @> '["store_banner"]'::jsonb) THEN
   RAISE EXCEPTION 'FAIL legacy package assignment did not clear addon price snapshot';
 END IF;
 v_json:=public.owner_list_regional_package_templates_with_banner_addon();
 IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_json) x WHERE x->>'id'=v_pkg_addon::text AND (x->>'store_banner_addon_price')::numeric=29.90) THEN
   RAISE EXCEPTION 'FAIL admin package list addon price';
 END IF;
 v_json:=public.owner_list_regional_grants_with_banner_addon();
 IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_json) x WHERE x->>'email'='banner-test-addon-e133@example.invalid' AND (x->>'store_banner_addon_price_snapshot')::numeric=19.90) THEN
   RAISE EXCEPTION 'FAIL grant list addon snapshot';
 END IF;
 PERFORM set_config('request.jwt.claim.sub','e1333333-0000-4000-8000-000000000002',true);
 PERFORM set_config('request.jwt.claims','{"sub":"e1333333-0000-4000-8000-000000000002","role":"authenticated","email":"banner-test-plain-e133@example.invalid"}',true);
 BEGIN
   PERFORM public.owner_save_regional_package_with_banner_addon(
     NULL,'Unauthorized package','',ARRAY['catalog_store']::text[],1,NULL,1.00);
   RAISE EXCEPTION 'EXPECTED non-owner access rejection';
 EXCEPTION WHEN OTHERS THEN
   IF SQLERRM='EXPECTED non-owner access rejection' THEN RAISE; END IF;
 END;
END $$;
RESET ROLE;
ROLLBACK;
