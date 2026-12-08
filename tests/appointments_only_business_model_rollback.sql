-- Only after 097 draft in TEST. Synthetic fixtures and state are rolled back.
BEGIN;
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
VALUES ('30970000-0000-0000-0000-000000000001','authenticated','authenticated','appointments-only-test@example.invalid','',now(),'{}','{}',now(),now());
UPDATE public.platform_settings SET registrations_open=true,setup_fee=1,setup_pix_key='test-only',setup_pix_recipient='test-only',setup_pix_city='SAO PAULO' WHERE id=true;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','30970000-0000-0000-0000-000000000001',true);
DO $$
DECLARE result jsonb; sid uuid;
BEGIN
 result:=public.request_store('Synthetic Booking Tenant','synthetic-booking-tenant',null,'appointments');
 sid:=(result->>'store_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM public.stores WHERE id=sid AND business_model='appointments' AND is_published=false AND approval_status='payment_pending') THEN RAISE EXCEPTION 'FAIL tenant not pending'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.store_members WHERE store_id=sid AND user_id=auth.uid() AND role='owner') THEN RAISE EXCEPTION 'FAIL owner membership'; END IF;
 BEGIN
  PERFORM public.booking_admin_get_setup(sid);
  RAISE EXCEPTION 'FAIL pending tenant can access booking setup';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='FAIL pending tenant can access booking setup' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.booking_admin_save_service(sid,NULL,'Synthetic service',NULL,'appointment',30,1000,0,true);
  RAISE EXCEPTION 'FAIL pending tenant can write booking service';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='FAIL pending tenant can write booking service' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
INSERT INTO public.platform_admins(user_id) VALUES('30970000-0000-0000-0000-000000000001');
SET LOCAL ROLE authenticated;
UPDATE public.stores SET approval_status='approved' WHERE slug='synthetic-booking-tenant';
RESET ROLE;
DELETE FROM public.platform_admins WHERE user_id='30970000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
DO $$
DECLARE sid uuid; setup jsonb; service_id uuid;
BEGIN
 SELECT id INTO sid FROM public.stores WHERE slug='synthetic-booking-tenant';
 setup:=public.booking_admin_get_setup(sid);
 IF setup->'settings'->>'timezone'<>'America/Sao_Paulo' THEN RAISE EXCEPTION 'FAIL setup unavailable'; END IF;
 service_id:=public.booking_admin_save_service(sid,NULL,'Synthetic service',NULL,'appointment',30,1000,0,true);
 IF service_id IS NULL THEN RAISE EXCEPTION 'FAIL service not created'; END IF;
 BEGIN
  UPDATE public.stores SET is_published=true WHERE id=sid;
  RAISE EXCEPTION 'FAIL tenant published a catalog';
 EXCEPTION WHEN OTHERS THEN
  IF SQLERRM='FAIL tenant published a catalog' THEN RAISE; END IF;
  IF SQLERRM NOT LIKE '%não publica catálogo%' THEN RAISE; END IF;
 END;
END $$;
RESET ROLE;
SELECT 'PASS pending gate, approved owner setup/service, no catalog publication; ROLLBACK' AS result;
ROLLBACK;
