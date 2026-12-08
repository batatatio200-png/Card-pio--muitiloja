-- TEST only, after migration appointments_only_business_model_test_20261208.
-- Synthetic owners and tenants; all database changes are rolled back.
BEGIN;
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) VALUES
 ('30980000-0000-0000-0000-000000000001','authenticated','authenticated','tenant-a@example.invalid','',now(),'{}','{}',now(),now()),
 ('30980000-0000-0000-0000-000000000002','authenticated','authenticated','tenant-b@example.invalid','',now(),'{}','{}',now(),now());
UPDATE public.platform_settings SET registrations_open=true,setup_fee=1,setup_pix_key='test-only',setup_pix_recipient='test-only',setup_pix_city='SAO PAULO' WHERE id=true;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','30980000-0000-0000-0000-000000000001',true);
SELECT public.request_store('Tenant A Synthetic','tenant-a-synthetic',null,'appointments');
SELECT set_config('request.jwt.claim.sub','30980000-0000-0000-0000-000000000002',true);
SELECT public.request_store('Tenant B Synthetic','tenant-b-synthetic',null,'appointments');
RESET ROLE;
-- Preserve synthetic ids in transaction-local settings so RLS does not hide tenant B from A.
SELECT set_config('test.tenant_a', (SELECT id::text FROM public.stores WHERE slug='tenant-a-synthetic'), true);
SELECT set_config('test.tenant_b', (SELECT id::text FROM public.stores WHERE slug='tenant-b-synthetic'), true);
INSERT INTO public.platform_admins(user_id) VALUES
 ('30980000-0000-0000-0000-000000000001'),('30980000-0000-0000-0000-000000000002');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','30980000-0000-0000-0000-000000000001',true);
UPDATE public.stores SET approval_status='approved' WHERE slug='tenant-a-synthetic';
SELECT set_config('request.jwt.claim.sub','30980000-0000-0000-0000-000000000002',true);
UPDATE public.stores SET approval_status='approved' WHERE slug='tenant-b-synthetic';
RESET ROLE;
DELETE FROM public.platform_admins WHERE user_id IN ('30980000-0000-0000-0000-000000000001','30980000-0000-0000-0000-000000000002');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','30980000-0000-0000-0000-000000000001',true);
DO $$
DECLARE a uuid; b uuid; setup jsonb; service_id uuid;
BEGIN
 a:=current_setting('test.tenant_a')::uuid;
 b:=current_setting('test.tenant_b')::uuid;
 IF a IS NULL OR b IS NULL OR a=b THEN RAISE EXCEPTION 'FAIL: synthetic tenant setup'; END IF;
 setup:=public.booking_admin_get_setup(a);
 IF setup->'settings'->>'timezone'<>'America/Sao_Paulo' THEN RAISE EXCEPTION 'FAIL: own tenant access denied'; END IF;
 service_id:=public.booking_admin_save_service(a,NULL,'Tenant A private service',NULL,'appointment',30,1000,0,true);
 IF service_id IS NULL THEN RAISE EXCEPTION 'FAIL: own tenant service write denied'; END IF;
 BEGIN
  PERFORM public.booking_admin_get_setup(b);
  RAISE EXCEPTION 'FAIL: cross-tenant setup read accepted';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='FAIL: cross-tenant setup read accepted' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.booking_admin_save_service(b,NULL,'Cross tenant write',NULL,'appointment',30,1000,0,true);
  RAISE EXCEPTION 'FAIL: cross-tenant service write accepted';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='FAIL: cross-tenant service write accepted' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.booking_admin_list_bookings(b,now(),now()+interval '1 day',NULL);
  RAISE EXCEPTION 'FAIL: cross-tenant booking list accepted';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='FAIL: cross-tenant booking list accepted' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.booking_admin_customer_history(b,'4165550101');
  RAISE EXCEPTION 'FAIL: cross-tenant customer history accepted';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='FAIL: cross-tenant customer history accepted' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
SET LOCAL ROLE anon;
DO $$
BEGIN
 BEGIN
  PERFORM public.booking_admin_get_setup('30980000-0000-0000-0000-000000000099'::uuid);
  RAISE EXCEPTION 'FAIL: anon booking setup RPC execution accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT 'PASS own-tenant read/write; cross-tenant setup, service, booking and history denied; anon RPC denied; ROLLBACK' AS result;
ROLLBACK;
