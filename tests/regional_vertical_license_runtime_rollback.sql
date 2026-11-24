-- TEST-only runtime test for the vertical-scoped regional license migration.
-- Uses synthetic auth/grant/store rows in one transaction and rolls everything back.
BEGIN;
INSERT INTO auth.users(id,aud,role,email,email_confirmed_at,created_at,updated_at,raw_app_meta_data,raw_user_meta_data,is_super_admin,is_sso_user,is_anonymous)
VALUES
 ('e7210000-0000-4000-8000-000000000001','authenticated','authenticated','vertical-owner-e721@example.invalid',now(),now(),now(),'{}','{}',false,false,false),
 ('e7210000-0000-4000-8000-000000000002','authenticated','authenticated','vertical-root-e721@example.invalid',now(),now(),now(),'{}','{}',false,false,false),
 ('e7210000-0000-4000-8000-000000000003','authenticated','authenticated','vertical-salon-e721@example.invalid',now(),now(),now(),'{}','{}',false,false,false),
 ('e7210000-0000-4000-8000-000000000004','authenticated','authenticated','vertical-lodging-e721@example.invalid',now(),now(),now(),'{}','{}',false,false,false);
INSERT INTO public.platform_admins(user_id) VALUES ('e7210000-0000-4000-8000-000000000001');
SELECT set_config('request.jwt.claim.sub','e7210000-0000-4000-8000-000000000001',true);
DO $$
DECLARE v_pkg jsonb; v_grant jsonb; v_grant_id uuid;
BEGIN
 v_pkg:=public.owner_save_regional_package_with_business_models(
   NULL,'All business model TEST','',ARRAY['catalog_store','catalog_sublicense']::text[],3,NULL,NULL,
   ARRAY['catalog','catalog_appointments','salon','hospitality']::text[]);
 v_grant:=public.owner_create_regional_grant_from_package_with_business_models(
   'vertical-root-e721@example.invalid',(v_pkg->>'package_id')::uuid,3,NULL,false,false);
 v_grant_id:=(v_grant->>'grant_id')::uuid;
 IF (SELECT business_models FROM public.regional_master_grants WHERE id=v_grant_id)
      IS DISTINCT FROM ARRAY['catalog','catalog_appointments','salon','hospitality']::text[] THEN
   RAISE EXCEPTION 'package business-model snapshot was not copied to root grant';
 END IF;
 PERFORM public.owner_set_regional_region(v_grant_id,'circle',0,0,10000,NULL);
END; $$;
UPDATE public.regional_master_grants SET status='active',payment_confirmed_at=now(),payment_confirmed_by='e7210000-0000-4000-8000-000000000001'
 WHERE regional_email='vertical-root-e721@example.invalid';
SELECT set_config('request.jwt.claim.sub','e7210000-0000-4000-8000-000000000002',true);
DO $$
DECLARE v_salon jsonb; v_lodging jsonb; v_parent uuid;
BEGIN
 SELECT id INTO v_parent FROM public.regional_master_grants WHERE regional_email='vertical-root-e721@example.invalid';
 v_salon:=public.client_create_partner_store_grant_with_business_models(
   v_parent,'vertical-salon-e721@example.invalid',1,ARRAY['salon']::text[]);
 v_lodging:=public.client_create_partner_store_grant_with_business_models(
   v_parent,'vertical-lodging-e721@example.invalid',1,ARRAY['hospitality']::text[]);
 IF (SELECT business_models FROM public.regional_master_grants WHERE id=(v_salon->>'grant_id')::uuid)
      IS DISTINCT FROM ARRAY['salon']::text[] THEN RAISE EXCEPTION 'salon child snapshot incorrect'; END IF;
 IF (SELECT business_models FROM public.regional_master_grants WHERE id=(v_lodging->>'grant_id')::uuid)
      IS DISTINCT FROM ARRAY['hospitality']::text[] THEN RAISE EXCEPTION 'lodging child snapshot incorrect'; END IF;
 -- A child may not delegate a branch the parent didn't assign it.
 BEGIN
   PERFORM public.client_create_partner_store_grant_with_business_models(
     v_parent,'vertical-bad-e721@example.invalid',1,ARRAY['salon','beauty']::text[]);
   RAISE EXCEPTION 'invalid or unauthorized business model array accepted';
 EXCEPTION WHEN OTHERS THEN
   IF SQLERRM='invalid or unauthorized business model array accepted' THEN RAISE; END IF;
 END;
END; $$;
SELECT set_config('request.jwt.claim.sub','e7210000-0000-4000-8000-000000000002',true);
DO $$
DECLARE v_salon uuid; v_lodging uuid;
BEGIN
 SELECT id INTO v_salon FROM public.regional_master_grants WHERE regional_email='vertical-salon-e721@example.invalid';
 SELECT id INTO v_lodging FROM public.regional_master_grants WHERE regional_email='vertical-lodging-e721@example.invalid';
 PERFORM public.client_confirm_partner_store_payment(v_salon);
 PERFORM public.client_confirm_partner_store_payment(v_lodging);
END; $$;
SELECT set_config('request.jwt.claim.sub','e7210000-0000-4000-8000-000000000003',true);
DO $$
DECLARE v_grant uuid; v_store jsonb; v_fail boolean:=false;
BEGIN
 SELECT id INTO v_grant FROM public.regional_master_grants WHERE regional_email='vertical-salon-e721@example.invalid';
 v_store:=public.regional_master_create_store_with_business_model(v_grant,'salon','Salon Synthetic','vertical-salon-e721',NULL,0,0);
 IF NOT EXISTS(SELECT 1 FROM public.stores WHERE id=(v_store->>'store_id')::uuid AND business_model='salon') THEN
   RAISE EXCEPTION 'salon store did not receive its business_model';
 END IF;
 BEGIN
   PERFORM public.regional_master_create_store_with_business_model(v_grant,'hospitality','Wrong branch','vertical-wrong-branch-e721',NULL,0,0);
 EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
 IF NOT v_fail THEN RAISE EXCEPTION 'salon child could create unauthorized lodging branch'; END IF;
 -- Legacy catalog-only RPC must not let a hospitality-only child create a catalog.
 SELECT id INTO v_grant FROM public.regional_master_grants WHERE regional_email='vertical-lodging-e721@example.invalid';
 v_fail:=false;
 BEGIN
   PERFORM public.regional_master_create_store(v_grant,'Wrong catalog','vertical-wrong-catalog-e721',NULL,0,0);
 EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
 IF NOT v_fail THEN RAISE EXCEPTION 'legacy catalog endpoint bypassed lodging-only branch scope'; END IF;
END; $$;
ROLLBACK;
