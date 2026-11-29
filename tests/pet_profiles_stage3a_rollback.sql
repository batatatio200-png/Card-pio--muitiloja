-- Stage 3A TEST only. Requires drafts 093, 094, 095 and 096 applied to isolated TEST.
-- Synthetic owners/stores/tutors/pets/bookings only. Entire test ends with ROLLBACK.
BEGIN;

INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) VALUES
('98000000-0000-0000-0000-000000000001','authenticated','authenticated','stage3a-owner-a@example.invalid','',now(),'{}','{}',now(),now()),
('98000000-0000-0000-0000-000000000002','authenticated','authenticated','stage3a-admin-a@example.invalid','',now(),'{}','{}',now(),now()),
('98000000-0000-0000-0000-000000000003','authenticated','authenticated','stage3a-cashier-a@example.invalid','',now(),'{}','{}',now(),now()),
('98000000-0000-0000-0000-000000000004','authenticated','authenticated','stage3a-kitchen-a@example.invalid','',now(),'{}','{}',now(),now()),
('98000000-0000-0000-0000-000000000005','authenticated','authenticated','stage3a-waiter-a@example.invalid','',now(),'{}','{}',now(),now()),
('98000000-0000-0000-0000-000000000006','authenticated','authenticated','stage3a-owner-b@example.invalid','',now(),'{}','{}',now(),now()),
('98000000-0000-0000-0000-000000000007','authenticated','authenticated','stage3a-outsider@example.invalid','',now(),'{}','{}',now(),now()),
('98000000-0000-0000-0000-000000000008','authenticated','authenticated','stage3a-unknown-role@example.invalid','',now(),'{}','{}',now(),now());

-- Temporary platform-admin membership is only to create approved synthetic test stores; removed immediately.
INSERT INTO public.platform_admins(user_id) VALUES('98000000-0000-0000-0000-000000000001');
SELECT set_config('request.jwt.claim.sub','98000000-0000-0000-0000-000000000001',true);
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published) VALUES
('98000000-0000-0000-0000-000000000011','Pet Stage3A A','pet-stage3a-test-a','98000000-0000-0000-0000-000000000001','approved','salon',false),
('98000000-0000-0000-0000-000000000012','Pet Stage3A B','pet-stage3a-test-b','98000000-0000-0000-0000-000000000006','approved','salon',false);
DELETE FROM public.platform_admins WHERE user_id='98000000-0000-0000-0000-000000000001';

INSERT INTO public.store_members(store_id,user_id,role) VALUES
('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000001','owner'),
('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000002','admin'),
('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000003','cashier'),
('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000004','kitchen'),
('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000005','waiter'),
('98000000-0000-0000-0000-000000000012','98000000-0000-0000-0000-000000000006','owner') ON CONFLICT DO NOTHING;
-- Test-only unknown role: relax the role CHECK only inside this transaction, add the synthetic membership,
-- then the test inserts one synthetic unknown role. The whole test ends in ROLLBACK,
-- which restores the constraint and removes the row.
DO $$ DECLARE c record; BEGIN
  SELECT conname INTO c FROM pg_constraint WHERE conrelid='public.store_members'::regclass AND pg_get_constraintdef(oid) LIKE '%role = ANY%';
  IF c.conname IS NULL THEN RAISE EXCEPTION 'FAIL: store_members role CHECK not found'; END IF;
  EXECUTE format('ALTER TABLE public.store_members DROP CONSTRAINT %I',c.conname);
  INSERT INTO public.store_members(store_id,user_id,role) VALUES('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000008','newly_invented_test_role');
END $$;
INSERT INTO public.booking_settings(store_id,timezone,minimum_notice_minutes,days_ahead,slot_interval_minutes,public_listing_enabled,require_manual_confirmation)
VALUES('98000000-0000-0000-0000-000000000011','America/Sao_Paulo',0,14,15,true,true);
INSERT INTO public.booking_customers(id,store_id,display_name,phone,phone_digits,email) VALUES
('98000000-0000-0000-0000-000000000021','98000000-0000-0000-0000-000000000011','Tutor Fixture','(11) 98000-0001','11980000001',NULL),
('98000000-0000-0000-0000-000000000022','98000000-0000-0000-0000-000000000012','Outro Tutor','(11) 98000-0002','11980000002',NULL);
INSERT INTO public.booking_services(id,store_id,name,description,booking_kind,duration_minutes,price_cents,deposit_cents,is_active)
VALUES('98000000-0000-0000-0000-000000000051','98000000-0000-0000-0000-000000000011','Banho Teste','Fictício','appointment',30,1000,0,true);
INSERT INTO public.booking_resources(id,store_id,name,resource_kind,capacity,is_active)
VALUES('98000000-0000-0000-0000-000000000061','98000000-0000-0000-0000-000000000011','Profissional Teste','professional',1,true);
INSERT INTO public.booking_service_resources(store_id,service_id,resource_id)
VALUES('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000051','98000000-0000-0000-0000-000000000061');
INSERT INTO public.booking_availability(store_id,resource_id,weekday_iso,is_open,opens_at,closes_at)
VALUES('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000061',extract(isodow FROM ((now() AT TIME ZONE 'America/Sao_Paulo')::date+5))::smallint,true,'00:00','23:59');

SET LOCAL ROLE authenticated;
DO $$
DECLARE pet uuid; result jsonb; quote_long jsonb; quote_short jsonb; quote_fallback jsonb; msg text; denied boolean;
BEGIN
  -- Owner creates options, exact price/duration overrides, and pet; defaults remain available when no override exists.
  PERFORM set_config('request.jwt.claim.sub','98000000-0000-0000-0000-000000000001',true);
  PERFORM public.booking_pet_admin_set_option('98000000-0000-0000-0000-000000000011','size','pequeno',1,true);
  PERFORM public.booking_pet_admin_set_option('98000000-0000-0000-0000-000000000011','size','médio',2,true);
  PERFORM public.booking_pet_admin_set_option('98000000-0000-0000-0000-000000000011','size','grande',3,true);
  PERFORM public.booking_pet_admin_set_option('98000000-0000-0000-0000-000000000011','coat','curta',1,true);
  PERFORM public.booking_pet_admin_set_option('98000000-0000-0000-0000-000000000011','coat','longa',2,true);
  PERFORM public.booking_pet_admin_save_service_rule('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000051','grande','longa',2500,90,true);
  PERFORM public.booking_pet_admin_save_service_rule('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000051','pequeno','curta',1400,30,true);
  pet:=public.booking_pet_admin_save_profile('98000000-0000-0000-0000-000000000011',NULL,'98000000-0000-0000-0000-000000000021','Pet Alfa','cachorro','SRD',(current_date-interval '2 years')::date,'grande','longa','macho',true,'Nota geral','PET_ALERT_SENTINEL_980_PRIVATE',true);

  quote_long:=public.booking_public_get_pet_service_quote('pet-stage3a-test-a','98000000-0000-0000-0000-000000000051','grande','longa',NULL);
  quote_short:=public.booking_public_get_pet_service_quote('pet-stage3a-test-a','98000000-0000-0000-0000-000000000051','pequeno','curta',NULL);
  quote_fallback:=public.booking_public_get_pet_service_quote('pet-stage3a-test-a','98000000-0000-0000-0000-000000000051','médio','curta',NULL);
  IF (quote_long->>'price_cents')::integer<>2500 OR (quote_long->>'duration_minutes')::integer<>90 THEN RAISE EXCEPTION 'FAIL: large/long override not selected'; END IF;
  IF (quote_short->>'price_cents')::integer<>1400 OR (quote_short->>'duration_minutes')::integer<>30 THEN RAISE EXCEPTION 'FAIL: small/short override not selected'; END IF;
  IF (quote_fallback->>'price_cents')::integer<>1000 OR (quote_fallback->>'duration_minutes')::integer<>30 THEN RAISE EXCEPTION 'FAIL: missing rule did not use service defaults'; END IF;

  -- List gives only has_alerts, never care_alerts. Individual get returns the alert and logs actor/time.
  result:=public.booking_pet_admin_list('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000021',false);
  IF jsonb_array_length(result)<>1 OR result->0->>'has_alerts'<>'true' OR result->0 ? 'care_alerts' THEN RAISE EXCEPTION 'FAIL: list returned alert text or omitted has_alerts'; END IF;
  result:=public.booking_pet_admin_get('98000000-0000-0000-0000-000000000011',pet);
  IF result->>'care_alerts'<>'PET_ALERT_SENTINEL_980_PRIVATE' THEN RAISE EXCEPTION 'FAIL: authorized get did not return alert'; END IF;

  -- Admin may also edit; guest-link access is not an auth.uid() team identity.
  PERFORM set_config('request.jwt.claim.sub','98000000-0000-0000-0000-000000000002',true);
  PERFORM public.booking_pet_admin_save_profile('98000000-0000-0000-0000-000000000011',pet,'98000000-0000-0000-0000-000000000021','Pet Alfa','cachorro','SRD',(current_date-interval '2 years')::date,'grande','longa','macho',true,'Atualizado por admin','PET_ALERT_SENTINEL_980_PRIVATE',true);
  -- Explicit read allowlist: owner/admin/cashier/waiter can get AND list.
  FOREACH msg IN ARRAY ARRAY['98000000-0000-0000-0000-000000000001','98000000-0000-0000-0000-000000000002','98000000-0000-0000-0000-000000000003','98000000-0000-0000-0000-000000000005'] LOOP
    PERFORM set_config('request.jwt.claim.sub',msg,true);
    result:=public.booking_pet_admin_get('98000000-0000-0000-0000-000000000011',pet);
    IF result->>'care_alerts'<>'PET_ALERT_SENTINEL_980_PRIVATE' THEN RAISE EXCEPTION 'FAIL: allowed same-store role could not get pet'; END IF;
    result:=public.booking_pet_admin_list('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000021',false);
    IF jsonb_array_length(result)<>1 OR result->0->>'has_alerts'<>'true' OR result->0 ? 'care_alerts' THEN RAISE EXCEPTION 'FAIL: allowed same-store role could not list pet safely'; END IF;
  END LOOP;
  -- Kitchen is a valid store_members role but is explicitly excluded from pet reads.
  FOREACH msg IN ARRAY ARRAY['98000000-0000-0000-0000-000000000004','98000000-0000-0000-0000-000000000008'] LOOP
    PERFORM set_config('request.jwt.claim.sub',msg,true);
    denied:=false; BEGIN PERFORM public.booking_pet_admin_get('98000000-0000-0000-0000-000000000011',pet); EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS m=MESSAGE_TEXT; IF m NOT LIKE 'Acesso restrito%' THEN RAISE; END IF; denied:=true; END;
    IF NOT denied THEN RAISE EXCEPTION 'FAIL: kitchen or invented role read pet get'; END IF;
    denied:=false; BEGIN PERFORM public.booking_pet_admin_list('98000000-0000-0000-0000-000000000011',NULL,false); EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS m=MESSAGE_TEXT; IF m NOT LIKE 'Acesso restrito%' THEN RAISE; END IF; denied:=true; END;
    IF NOT denied THEN RAISE EXCEPTION 'FAIL: kitchen or invented role read pet list'; END IF;
  END LOOP;

  -- Other store and unlinked authenticated user denied; non-admin staff cannot write.
  PERFORM set_config('request.jwt.claim.sub','98000000-0000-0000-0000-000000000006',true);
  denied:=false; BEGIN PERFORM public.booking_pet_admin_get('98000000-0000-0000-0000-000000000011',pet); EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; IF msg NOT LIKE 'Acesso restrito%' THEN RAISE; END IF; denied:=true; END;
  IF NOT denied THEN RAISE EXCEPTION 'FAIL: other-store owner read pet'; END IF;
  PERFORM set_config('request.jwt.claim.sub','98000000-0000-0000-0000-000000000007',true);
  denied:=false; BEGIN PERFORM public.booking_pet_admin_list('98000000-0000-0000-0000-000000000011',NULL,false); EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; IF msg NOT LIKE 'Acesso restrito%' THEN RAISE; END IF; denied:=true; END;
  IF NOT denied THEN RAISE EXCEPTION 'FAIL: non-member read pet'; END IF;
  PERFORM set_config('request.jwt.claim.sub','98000000-0000-0000-0000-000000000003',true);
  denied:=false; BEGIN PERFORM public.booking_pet_admin_save_profile('98000000-0000-0000-0000-000000000011',pet,'98000000-0000-0000-0000-000000000021','Tamper','cachorro',NULL,NULL,'grande','longa',NULL,NULL,NULL,'no',true); EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; IF msg NOT LIKE 'Criação e edição restritas%' THEN RAISE; END IF; denied:=true; END;
  IF NOT denied THEN RAISE EXCEPTION 'FAIL: cashier edited pet'; END IF;
  denied:=false; BEGIN PERFORM public.booking_pet_admin_set_option('98000000-0000-0000-0000-000000000011','size','forbidden',10,true); EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; IF msg NOT LIKE 'Configuração restrita%' THEN RAISE; END IF; denied:=true; END;
  IF NOT denied THEN RAISE EXCEPTION 'FAIL: cashier changed pet options'; END IF;
  denied:=false; BEGIN PERFORM public.booking_pet_admin_save_service_rule('98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000051','grande','longa',100,60,true); EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; IF msg NOT LIKE 'Regra de preço/duração restrita%' THEN RAISE; END IF; denied:=true; END;
  IF NOT denied THEN RAISE EXCEPTION 'FAIL: cashier changed service price/duration'; END IF;

  RAISE NOTICE 'PASS: profile CRUD permissions, team reads, access isolation, has_alerts-only list, view audit, service rule overrides/fallback.';
END $$;

RESET ROLE;
DO $$
DECLARE p uuid;
BEGIN
 SELECT id INTO p FROM public.booking_pets WHERE store_id='98000000-0000-0000-0000-000000000011' AND customer_id='98000000-0000-0000-0000-000000000021' AND name='Pet Alfa';
 IF p IS NULL OR (SELECT count(*) FROM public.booking_pet_audit_events e WHERE e.pet_id=p AND e.event_type='viewed' AND e.actor_id IN ('98000000-0000-0000-0000-000000000001','98000000-0000-0000-0000-000000000002','98000000-0000-0000-0000-000000000003','98000000-0000-0000-0000-000000000005'))<>6 THEN RAISE EXCEPTION 'FAIL: view audit missing actor/time events for store team'; END IF;
 IF EXISTS(SELECT 1 FROM public.booking_pet_audit_events e WHERE e.pet_id=p AND e.details::text LIKE '%PET_ALERT_SENTINEL_980_PRIVATE%') THEN RAISE EXCEPTION 'FAIL: private alert copied into audit details'; END IF;
END $$;
DO $$
DECLARE cat jsonb; slots jsonb; quote jsonb; public_result jsonb; public_existing jsonb; pet_id uuid; service_id uuid:='98000000-0000-0000-0000-000000000051'; resource_id uuid:='98000000-0000-0000-0000-000000000061'; d date:=(now() AT TIME ZONE 'America/Sao_Paulo')::date+5; denied boolean; m text;
BEGIN
  -- Public views and quotes must not expose private alerts.
  cat:=public.booking_public_get_catalog('pet-stage3a-test-a');
  IF position('PET_ALERT_SENTINEL_980_PRIVATE' IN cat::text)>0 OR cat ? 'pets' OR cat ? 'care_alerts' THEN RAISE EXCEPTION 'FAIL: public catalog leaked pet alert'; END IF;
  quote:=public.booking_public_get_pet_service_quote('pet-stage3a-test-a',service_id,'grande','longa',NULL);
  IF position('PET_ALERT_SENTINEL_980_PRIVATE' IN quote::text)>0 OR quote ? 'care_alerts' THEN RAISE EXCEPTION 'FAIL: public quote leaked alert'; END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO slots FROM public.booking_public_list_pet_slots('pet-stage3a-test-a',service_id,d,resource_id,'pequeno','curta',NULL) x;
  IF position('PET_ALERT_SENTINEL_980_PRIVATE' IN slots::text)>0 THEN RAISE EXCEPTION 'FAIL: public slots leaked alert'; END IF;
  IF NOT (public.booking_public_get_pet_options('pet-stage3a-test-a')->'sizes' ? 'pequeno') THEN RAISE EXCEPTION 'FAIL: public safe options absent'; END IF;

  -- One 90-minute booking blocks partially overlapping short slots; adjacent slot is available.
  INSERT INTO public.booking_pets(id,store_id,customer_id,name,species,size_label,coat_type,care_alerts)
  VALUES('98000000-0000-0000-0000-000000000031','98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000021','Overlap Long','dog','grande','longa','PRIVATE_FIXTURE_ALERT');
  INSERT INTO public.service_bookings(id,store_id,customer_id,service_id,resource_id,pet_id,booking_kind,starts_at,ends_at,status,service_name_snapshot,price_cents_snapshot,deposit_cents_snapshot,pet_size_snapshot,pet_coat_snapshot,service_duration_minutes_snapshot)
  VALUES('98000000-0000-0000-0000-000000000071','98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000021',service_id,resource_id,'98000000-0000-0000-0000-000000000031','appointment',(d+time '10:00') AT TIME ZONE 'America/Sao_Paulo',(d+time '11:30') AT TIME ZONE 'America/Sao_Paulo','confirmed','Banho Teste',2500,0,'grande','longa',90);
  SELECT coalesce(jsonb_agg(x.local_label),'[]'::jsonb) INTO slots FROM public.booking_public_list_pet_slots('pet-stage3a-test-a',service_id,d,resource_id,'pequeno','curta',NULL) x;
  IF slots ? '11:00' OR NOT slots ? '11:30' THEN RAISE EXCEPTION 'FAIL: 90m interval overlap/adjacency not respected'; END IF;

  -- A 30m booking partially blocks a 30m candidate starting 15m earlier.
  INSERT INTO public.service_bookings(id,store_id,customer_id,service_id,resource_id,booking_kind,starts_at,ends_at,status,service_name_snapshot,price_cents_snapshot,deposit_cents_snapshot,service_duration_minutes_snapshot)
  VALUES('98000000-0000-0000-0000-000000000072','98000000-0000-0000-0000-000000000011','98000000-0000-0000-0000-000000000021',service_id,resource_id,'appointment',(d+time '13:00') AT TIME ZONE 'America/Sao_Paulo',(d+time '13:30') AT TIME ZONE 'America/Sao_Paulo','confirmed','Banho Teste',1400,0,30);
  SELECT coalesce(jsonb_agg(x.local_label),'[]'::jsonb) INTO slots FROM public.booking_public_list_pet_slots('pet-stage3a-test-a',service_id,d,resource_id,'pequeno','curta',NULL) x;
  IF slots ? '12:45' OR NOT slots ? '13:30' THEN RAISE EXCEPTION 'FAIL: partial overlap/adjacency not respected'; END IF;

  -- Public booking result is generic: no phone lookup/list, pet fields or alert text.
  public_result:=public.booking_public_request_pet_appointment('pet-stage3a-test-a',service_id,resource_id,d,time '16:00','Tutor Publico','11980000009',NULL,NULL,'Pet Publico','cachorro',NULL,NULL,'grande','longa','macho',false,NULL,'PET_ALERT_SENTINEL_980_PRIVATE',NULL);
  IF position('PET_ALERT_SENTINEL_980_PRIVATE' IN public_result::text)>0 OR public_result ? 'pet' OR public_result ? 'care_alerts' THEN RAISE EXCEPTION 'FAIL: public registration response leaked private data'; END IF;
  public_existing:=public.booking_public_request_pet_appointment('pet-stage3a-test-a',service_id,resource_id,d,time '18:00','Tutor Existing Phone','11980000001',NULL,NULL,'Pet Existing','cachorro',NULL,NULL,'pequeno','curta','fêmea',false,NULL,'PET_ALERT_SENTINEL_980_PRIVATE',NULL);
  IF (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(public_result) k) IS DISTINCT FROM (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(public_existing) k)
    OR public_existing->>'message'<>'Pedido enviado; aguarde a confirmação do estabelecimento.'
    OR position('PET_ALERT_SENTINEL_980_PRIVATE' IN public_existing::text)>0 THEN RAISE EXCEPTION 'FAIL: public response differs/exposes whether phone existed'; END IF;
  SELECT b.pet_id INTO pet_id FROM public.service_bookings b WHERE b.id=(public_result->>'booking_id')::uuid AND b.store_id='98000000-0000-0000-0000-000000000011';
  IF pet_id IS NULL OR NOT EXISTS(SELECT 1 FROM public.booking_pets p WHERE p.id=pet_id AND p.care_alerts='PET_ALERT_SENTINEL_980_PRIVATE') THEN RAISE EXCEPTION 'FAIL: public pet/booking not persisted with private alert'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.service_bookings b WHERE b.id=(public_result->>'booking_id')::uuid AND b.price_cents_snapshot=2500 AND b.service_duration_minutes_snapshot=90 AND b.ends_at-b.starts_at=interval '90 minutes') THEN RAISE EXCEPTION 'FAIL: price/duration snapshots not stored'; END IF;

  -- Future rule edits must not rewrite the booking snapshots; overlapping 30m attempt is rejected against 90m reservation.
  UPDATE public.booking_service_pet_pricing_rules AS r SET price_cents=3000,duration_minutes=120,updated_at=now()
   WHERE r.store_id='98000000-0000-0000-0000-000000000011' AND r.service_id='98000000-0000-0000-0000-000000000051' AND r.size_label='grande' AND r.coat_type='longa';
  quote:=public.booking_public_get_pet_service_quote('pet-stage3a-test-a',service_id,'grande','longa',NULL);
  IF (quote->>'price_cents')::integer<>3000 OR (quote->>'duration_minutes')::integer<>120 THEN RAISE EXCEPTION 'FAIL: updated service rule did not take effect'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.service_bookings b WHERE b.id=(public_result->>'booking_id')::uuid AND b.price_cents_snapshot=2500 AND b.service_duration_minutes_snapshot=90 AND b.ends_at-b.starts_at=interval '90 minutes') THEN RAISE EXCEPTION 'FAIL: service rule edit changed booked snapshot'; END IF;
  denied:=false;
  BEGIN
    public_result:=public.booking_public_request_pet_appointment('pet-stage3a-test-a',service_id,resource_id,d,time '16:15','Tutor Publico','11980000009',NULL,NULL,'Pet Outra','cachorro',NULL,NULL,'pequeno','curta','macho',false,NULL,'another private alert',NULL);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS m=MESSAGE_TEXT;
    IF m NOT LIKE 'Esse horário acabou de ficar indisponível%' THEN RAISE; END IF;
    denied:=true;
  END;
  IF NOT denied THEN RAISE EXCEPTION 'FAIL: overlapping second booking was accepted'; END IF;

  -- Anon cannot call private RPCs or the service-role-only registration writer.
  SET LOCAL ROLE anon;
  denied:=false; BEGIN PERFORM public.booking_pet_admin_get('98000000-0000-0000-0000-000000000011',pet_id); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
  IF NOT denied THEN RAISE EXCEPTION 'FAIL: anon called pet get'; END IF;
  denied:=false; BEGIN PERFORM public.booking_pet_admin_list('98000000-0000-0000-0000-000000000011',NULL,false); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
  IF NOT denied THEN RAISE EXCEPTION 'FAIL: anon called pet list'; END IF;
  denied:=false; BEGIN PERFORM public.booking_public_request_pet_appointment('pet-stage3a-test-a',service_id,resource_id,d,time '18:00','Anon','11980000010',NULL,NULL,'Anon Pet','dog',NULL,NULL,'pequeno','curta',NULL,NULL,NULL,'secret',NULL); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
  IF NOT denied THEN RAISE EXCEPTION 'FAIL: anon called service-role public booking writer'; END IF;
END $$;

RESET ROLE;
DO $$
DECLARE r jsonb; i integer;
BEGIN
  FOR i IN 1..5 LOOP
    r:=public.booking_public_phone_rate_limit(repeat('a',64));
    IF r->>'allowed'<>'true' THEN RAISE EXCEPTION 'FAIL: phone limiter blocked before configured ceiling'; END IF;
  END LOOP;
  r:=public.booking_public_phone_rate_limit(repeat('a',64));
  IF r->>'allowed'<>'false' THEN RAISE EXCEPTION 'FAIL: phone limiter did not block request six'; END IF;
  IF has_function_privilege('anon','public.booking_public_phone_rate_limit(text)','EXECUTE') THEN RAISE EXCEPTION 'FAIL: anon can call phone limiter directly'; END IF;
END $$;
SELECT 'PASS: Stage 3A profile permissions, alert privacy, audit, price/duration overrides and fallback, overlap checks, snapshot immutability, public response, and phone-rate-limit test; ROLLBACK follows.' AS stage3a_test_result;
ROLLBACK;
