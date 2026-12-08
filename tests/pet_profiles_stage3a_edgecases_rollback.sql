-- Stage 3A TEST-only supplemental role/non-enumeration checks. Synthetic fixture, ROLLBACK at end.
BEGIN;
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) VALUES
('98100000-0000-0000-0000-000000000001','authenticated','authenticated','stage3a-edge-owner@example.invalid','',now(),'{}','{}',now(),now()),
('98100000-0000-0000-0000-000000000002','authenticated','authenticated','stage3a-edge-admin@example.invalid','',now(),'{}','{}',now(),now()),
('98100000-0000-0000-0000-000000000003','authenticated','authenticated','stage3a-edge-cashier@example.invalid','',now(),'{}','{}',now(),now());
INSERT INTO public.platform_admins(user_id) VALUES('98100000-0000-0000-0000-000000000001');
SELECT set_config('request.jwt.claim.sub','98100000-0000-0000-0000-000000000001',true);
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
VALUES('98100000-0000-0000-0000-000000000011','Stage3A Edge','pet-stage3a-edge','98100000-0000-0000-0000-000000000001','approved','salon',false);
DELETE FROM public.platform_admins WHERE user_id='98100000-0000-0000-0000-000000000001';
INSERT INTO public.store_members(store_id,user_id,role) VALUES
('98100000-0000-0000-0000-000000000011','98100000-0000-0000-0000-000000000002','admin'),
('98100000-0000-0000-0000-000000000011','98100000-0000-0000-0000-000000000003','cashier')
ON CONFLICT DO NOTHING;
INSERT INTO public.booking_settings(store_id,timezone,minimum_notice_minutes,days_ahead,slot_interval_minutes,public_listing_enabled,require_manual_confirmation)
VALUES('98100000-0000-0000-0000-000000000011','America/Sao_Paulo',0,14,15,true,true);
INSERT INTO public.booking_customers(id,store_id,display_name,phone,phone_digits,email)
VALUES('98100000-0000-0000-0000-000000000021','98100000-0000-0000-0000-000000000011','Existing Tutor','(11) 98100-0001','11981000001',NULL);
INSERT INTO public.booking_services(id,store_id,name,booking_kind,duration_minutes,price_cents,deposit_cents,is_active)
VALUES('98100000-0000-0000-0000-000000000051','98100000-0000-0000-0000-000000000011','Banho Edge','appointment',30,1000,0,true);
INSERT INTO public.booking_availability(store_id,resource_id,weekday_iso,is_open,opens_at,closes_at)
VALUES('98100000-0000-0000-0000-000000000011',NULL,extract(isodow FROM ((now() AT TIME ZONE 'America/Sao_Paulo')::date+5))::smallint,true,'00:00','23:59');

SET LOCAL ROLE authenticated;
DO $$
DECLARE pet uuid; denied boolean; m text;
BEGIN
 PERFORM set_config('request.jwt.claim.sub','98100000-0000-0000-0000-000000000001',true);
 pet:=public.booking_pet_admin_save_profile('98100000-0000-0000-0000-000000000011',NULL,'98100000-0000-0000-0000-000000000021','Pet Edge','cachorro',NULL,NULL,'pequeno','curta',NULL,NULL,NULL,'PRIVATE_EDGE_ALERT',true);
 PERFORM set_config('request.jwt.claim.sub','98100000-0000-0000-0000-000000000002',true);
 PERFORM public.booking_pet_admin_save_profile('98100000-0000-0000-0000-000000000011',pet,'98100000-0000-0000-0000-000000000021','Pet Edge Editado','cachorro',NULL,NULL,'pequeno','curta',NULL,NULL,'admin edit','PRIVATE_EDGE_ALERT',true);
 PERFORM set_config('request.jwt.claim.sub','98100000-0000-0000-0000-000000000003',true);
 denied:=false; BEGIN PERFORM public.booking_pet_admin_set_option('98100000-0000-0000-0000-000000000011','size','outro',5,true); EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS m=MESSAGE_TEXT; IF m NOT LIKE 'Configuração restrita%' THEN RAISE; END IF; denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'FAIL: cashier configured options'; END IF;
 denied:=false; BEGIN PERFORM public.booking_pet_admin_save_service_rule('98100000-0000-0000-0000-000000000011','98100000-0000-0000-0000-000000000051','pequeno','curta',500,45,true); EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS m=MESSAGE_TEXT; IF m NOT LIKE 'Regra de preço/duração restrita%' THEN RAISE; END IF; denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'FAIL: cashier changed service pricing'; END IF;
END $$;

RESET ROLE;
SET LOCAL ROLE anon;
DO $$
DECLARE denied boolean;
BEGIN
 denied:=false; BEGIN PERFORM public.booking_pet_admin_list('98100000-0000-0000-0000-000000000011',NULL,false); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'FAIL: anon called pet list'; END IF;
 IF has_function_privilege('anon','public.booking_pet_admin_list(uuid,uuid,boolean)','EXECUTE') THEN RAISE EXCEPTION 'FAIL: anon granted pet list'; END IF;
END $$;
RESET ROLE;

DO $$
DECLARE a jsonb; b jsonb; day date:=(now() AT TIME ZONE 'America/Sao_Paulo')::date+5;
BEGIN
 a:=public.booking_public_request_pet_appointment('pet-stage3a-edge','98100000-0000-0000-0000-000000000051',NULL,day,time '10:00','Brand New Tutor','11981000009',NULL,NULL,'New Pet','dog',NULL,NULL,'pequeno','curta',NULL,false,NULL,'PRIVATE_EDGE_ALERT',NULL);
 b:=public.booking_public_request_pet_appointment('pet-stage3a-edge','98100000-0000-0000-0000-000000000051',NULL,day,time '11:00','Existing Tutor Updated','11981000001',NULL,NULL,'Another Pet','dog',NULL,NULL,'pequeno','curta',NULL,false,NULL,'PRIVATE_EDGE_ALERT',NULL);
 IF a->>'message' IS DISTINCT FROM b->>'message' OR a->>'status' IS DISTINCT FROM b->>'status'
   OR a ? 'pet' OR b ? 'pet' OR a ? 'care_alerts' OR b ? 'care_alerts'
   OR position('PRIVATE_EDGE_ALERT' IN a::text)>0 OR position('PRIVATE_EDGE_ALERT' IN b::text)>0 THEN
   RAISE EXCEPTION 'FAIL: public response reveals whether normalized phone already existed or exposes private fields';
 END IF;
 RAISE NOTICE 'PASS: admin edit, cashier write denials, anon list denial, and public new/existing phone responses are non-enumerating.';
END $$;
ROLLBACK;
