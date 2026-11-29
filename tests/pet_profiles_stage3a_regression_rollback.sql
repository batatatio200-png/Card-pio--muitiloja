-- TEST-only regression: salon base vs pet fallback, plus unchanged hospitality functions.
-- Run unchanged once before and once after the 096 allowlist correction; all fixture DDL/data ROLLBACK.
BEGIN;
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
VALUES('98200000-0000-0000-0000-000000000001','authenticated','authenticated','stage3a-reg-owner@example.invalid','',now(),'{}','{}',now(),now());
INSERT INTO public.platform_admins(user_id) VALUES('98200000-0000-0000-0000-000000000001');
SELECT set_config('request.jwt.claim.sub','98200000-0000-0000-0000-000000000001',true);
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published) VALUES
('98200000-0000-0000-0000-000000000011','Stage3A Salon Regression','stage3a-reg-salon','98200000-0000-0000-0000-000000000001','approved','salon',false),
('98200000-0000-0000-0000-000000000012','Stage3A Stay Regression','stage3a-reg-stay','98200000-0000-0000-0000-000000000001','approved','hospitality',false);
DELETE FROM public.platform_admins WHERE user_id='98200000-0000-0000-0000-000000000001';
INSERT INTO public.booking_settings(store_id,timezone,minimum_notice_minutes,days_ahead,slot_interval_minutes,public_listing_enabled,require_manual_confirmation) VALUES
('98200000-0000-0000-0000-000000000011','America/Sao_Paulo',0,14,15,true,true),
('98200000-0000-0000-0000-000000000012','America/Sao_Paulo',0,14,15,true,true);
INSERT INTO public.booking_services(id,store_id,name,description,booking_kind,duration_minutes,price_cents,deposit_cents,is_active) VALUES
('98200000-0000-0000-0000-000000000051','98200000-0000-0000-0000-000000000011','Corte regressão','Fictício','appointment',30,1000,0,true),
('98200000-0000-0000-0000-000000000052','98200000-0000-0000-0000-000000000012','Hospedagem regressão','Fictício','stay',1440,5000,0,true);
INSERT INTO public.booking_resources(id,store_id,name,resource_kind,capacity,is_active) VALUES
('98200000-0000-0000-0000-000000000061','98200000-0000-0000-0000-000000000011','Profissional regressão','professional',1,true),
('98200000-0000-0000-0000-000000000062','98200000-0000-0000-0000-000000000012','Unidade regressão','unit',2,true);
INSERT INTO public.booking_service_resources(store_id,service_id,resource_id) VALUES
('98200000-0000-0000-0000-000000000011','98200000-0000-0000-0000-000000000051','98200000-0000-0000-0000-000000000061'),
('98200000-0000-0000-0000-000000000012','98200000-0000-0000-0000-000000000052','98200000-0000-0000-0000-000000000062');
INSERT INTO public.booking_availability(store_id,resource_id,weekday_iso,is_open,opens_at,closes_at)
VALUES('98200000-0000-0000-0000-000000000011','98200000-0000-0000-0000-000000000061',extract(isodow FROM ((now() AT TIME ZONE 'America/Sao_Paulo')::date+5))::smallint,true,'09:00','12:00');
CREATE TEMP TABLE stage3a_regression_report(result jsonb) ON COMMIT DROP;
DO $$
DECLARE d date:=(now() AT TIME ZONE 'America/Sao_Paulo')::date+5; cin date:=(now() AT TIME ZONE 'America/Sao_Paulo')::date+6; cout date:=(now() AT TIME ZONE 'America/Sao_Paulo')::date+8;
 base_slots jsonb; pet_slots jsonb; quote jsonb; base_res jsonb; pet_res jsonb; stay_options jsonb; stay_res jsonb; a record; b record; sr record;
BEGIN
 IF (SELECT count(*) FROM public.booking_service_pet_pricing_rules WHERE store_id='98200000-0000-0000-0000-000000000011')<>0 THEN RAISE EXCEPTION 'Unexpected pet rule'; END IF;
 SELECT coalesce(jsonb_agg(local_label ORDER BY slot_start),'[]'::jsonb) INTO base_slots FROM public.booking_public_list_slots('stage3a-reg-salon','98200000-0000-0000-0000-000000000051',d,'98200000-0000-0000-0000-000000000061');
 SELECT coalesce(jsonb_agg(local_label ORDER BY slot_start),'[]'::jsonb) INTO pet_slots FROM public.booking_public_list_pet_slots('stage3a-reg-salon','98200000-0000-0000-0000-000000000051',d,'98200000-0000-0000-0000-000000000061','pequeno','curta',NULL);
 quote:=public.booking_public_get_pet_service_quote('stage3a-reg-salon','98200000-0000-0000-0000-000000000051','pequeno','curta',NULL);
 IF base_slots IS DISTINCT FROM pet_slots THEN RAISE EXCEPTION 'Salon slots differ: base %, pet %',base_slots,pet_slots; END IF;
 IF quote->>'price_cents'<>'1000' OR quote->>'duration_minutes'<>'30' THEN RAISE EXCEPTION 'Fallback quote differs: %',quote; END IF;
 base_res:=public.booking_public_request_appointment('stage3a-reg-salon','98200000-0000-0000-0000-000000000051','98200000-0000-0000-0000-000000000061',d,time '09:00','Salon Base','11982000001',NULL,NULL);
 pet_res:=public.booking_public_request_pet_appointment('stage3a-reg-salon','98200000-0000-0000-0000-000000000051','98200000-0000-0000-0000-000000000061',d,time '09:30','Salon Pet Fallback','11982000002',NULL,NULL,'Pet Fallback','cachorro',NULL,NULL,'pequeno','curta',NULL,false,NULL,NULL,NULL);
 SELECT status,price_cents_snapshot,ends_at-starts_at AS duration INTO a FROM public.service_bookings WHERE id=(base_res->>'booking_id')::uuid;
 SELECT status,price_cents_snapshot,ends_at-starts_at AS duration,service_duration_minutes_snapshot INTO b FROM public.service_bookings WHERE id=(pet_res->>'booking_id')::uuid;
 IF a.status IS DISTINCT FROM b.status OR a.price_cents_snapshot IS DISTINCT FROM b.price_cents_snapshot OR a.duration IS DISTINCT FROM b.duration OR b.duration<>interval '30 minutes' OR b.service_duration_minutes_snapshot<>30 THEN RAISE EXCEPTION 'Salon reservation differs: %, %',row_to_json(a),row_to_json(b); END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('resource_id',resource_id,'resource_name',resource_name,'capacity',resource_capacity,'nights',night_count,'rate',price_per_night_cents,'total',total_price_cents,'deposit',deposit_cents) ORDER BY resource_id),'[]'::jsonb) INTO stay_options
 FROM public.booking_public_list_stays('stage3a-reg-stay','98200000-0000-0000-0000-000000000052',cin,cout,1);
 IF jsonb_array_length(stay_options)<>1 OR stay_options->0->>'nights'<>'2' OR stay_options->0->>'total'<>'10000' THEN RAISE EXCEPTION 'Stay options differ: %',stay_options; END IF;
 stay_res:=public.booking_public_request_stay('stage3a-reg-stay','98200000-0000-0000-0000-000000000052','98200000-0000-0000-0000-000000000062',cin,cout,1,'Stay Guest','11982000003',NULL,NULL);
 SELECT status,booking_kind,stay_nights,total_price_cents_snapshot,ends_at-starts_at AS duration INTO sr FROM public.service_bookings WHERE id=(stay_res->>'booking_id')::uuid;
 IF sr.status<>'requested' OR sr.booking_kind<>'stay' OR sr.stay_nights<>2 OR sr.total_price_cents_snapshot<>10000 OR sr.duration<>interval '2 days' THEN RAISE EXCEPTION 'Stay reservation differs: %, response %',row_to_json(sr),stay_res; END IF;
 INSERT INTO stage3a_regression_report(result) VALUES(jsonb_build_object('salon_base_slots',base_slots,'salon_pet_fallback_slots',pet_slots,'salon_fallback_quote',quote,
  'salon_base_reservation',jsonb_build_object('status',a.status,'price_cents',a.price_cents_snapshot,'duration_minutes',extract(epoch FROM a.duration)/60),
  'salon_pet_reservation',jsonb_build_object('status',b.status,'price_cents',b.price_cents_snapshot,'duration_minutes',extract(epoch FROM b.duration)/60,'duration_snapshot_minutes',b.service_duration_minutes_snapshot),
  'hospitality_stay_options',stay_options,'hospitality_reservation',stay_res,'assertions','PASS: salon slots and fallback reservation match; hospitality slots and reservation pass.'));
END $$;
SELECT result AS regression_result FROM stage3a_regression_report;
ROLLBACK;
