-- TEST only. Requires 093_pet_profiles_stage1.draft.sql and
-- 094_pet_profile_admin_rpcs.draft.sql already applied to isolated TEST.
-- Creates synthetic fixtures and rolls them all back.
BEGIN;

INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
VALUES
 ('97000000-0000-0000-0000-000000000001','authenticated','authenticated','pet-rpc-owner-a@example.invalid','',now(),'{}','{}',now(),now()),
 ('97000000-0000-0000-0000-000000000002','authenticated','authenticated','pet-rpc-admin-a@example.invalid','',now(),'{}','{}',now(),now()),
 ('97000000-0000-0000-0000-000000000003','authenticated','authenticated','pet-rpc-owner-b@example.invalid','',now(),'{}','{}',now(),now()),
 ('97000000-0000-0000-0000-000000000004','authenticated','authenticated','pet-rpc-nonmember@example.invalid','',now(),'{}','{}',now(),now());

-- A temporary platform-admin fixture is needed because the TEST database has the
-- same protected approval trigger as production. Remove it immediately after store setup.
INSERT INTO public.platform_admins(user_id) VALUES ('97000000-0000-0000-0000-000000000001');
SELECT set_config('request.jwt.claim.sub','97000000-0000-0000-0000-000000000001',true);
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
VALUES
 ('97000000-0000-0000-0000-000000000011','Pet RPC Test A','pet-rpc-test-a','97000000-0000-0000-0000-000000000001','approved','salon',false),
 ('97000000-0000-0000-0000-000000000012','Pet RPC Test B','pet-rpc-test-b','97000000-0000-0000-0000-000000000003','approved','salon',false);
DELETE FROM public.platform_admins WHERE user_id='97000000-0000-0000-0000-000000000001';

INSERT INTO public.store_members(store_id,user_id,role) VALUES
 ('97000000-0000-0000-0000-000000000011','97000000-0000-0000-0000-000000000001','owner'),
 ('97000000-0000-0000-0000-000000000011','97000000-0000-0000-0000-000000000002','admin'),
 ('97000000-0000-0000-0000-000000000012','97000000-0000-0000-0000-000000000003','owner')
ON CONFLICT DO NOTHING;

INSERT INTO public.booking_settings(store_id,timezone,minimum_notice_minutes,days_ahead,slot_interval_minutes,public_listing_enabled,require_manual_confirmation)
VALUES ('97000000-0000-0000-0000-000000000011','America/Sao_Paulo',0,30,30,true,true);

INSERT INTO public.booking_customers(id,store_id,display_name,phone,phone_digits,email)
VALUES
 ('97000000-0000-0000-0000-000000000021','97000000-0000-0000-0000-000000000011','Tutor A','11960000001','11960000001',null),
 ('97000000-0000-0000-0000-000000000022','97000000-0000-0000-0000-000000000011','Tutor A2','11960000002','11960000002',null),
 ('97000000-0000-0000-0000-000000000023','97000000-0000-0000-0000-000000000012','Tutor B','11960000003','11960000003',null);

INSERT INTO public.booking_services(id,store_id,name,description,booking_kind,duration_minutes,price_cents,deposit_cents,is_active)
VALUES ('97000000-0000-0000-0000-000000000051','97000000-0000-0000-0000-000000000011','Banho público teste','Serviço fictício',
 'appointment',30,1000,0,true);
INSERT INTO public.booking_resources(id,store_id,name,resource_kind,capacity,is_active)
VALUES ('97000000-0000-0000-0000-000000000061','97000000-0000-0000-0000-000000000011','Profissional teste','professional',1,true);
INSERT INTO public.booking_service_resources(store_id,service_id,resource_id)
VALUES ('97000000-0000-0000-0000-000000000011','97000000-0000-0000-0000-000000000051','97000000-0000-0000-0000-000000000061');
INSERT INTO public.booking_availability(store_id,resource_id,weekday_iso,is_open,opens_at,closes_at)
VALUES ('97000000-0000-0000-0000-000000000011','97000000-0000-0000-0000-000000000061',
 extract(isodow FROM ((now() AT TIME ZONE 'America/Sao_Paulo')::date+3))::smallint,true,'00:00','23:59');

SET LOCAL ROLE authenticated;
DO $$
DECLARE
 v_pet_id uuid;
 v_doc jsonb;
 v_list jsonb;
 v_message text;
 v_rejected boolean;
BEGIN
  -- Positive: store owner creates, edits, lists and reads alert through only the RPCs.
  PERFORM set_config('request.jwt.claim.sub','97000000-0000-0000-0000-000000000001',true);
  v_pet_id:=public.booking_pet_admin_save(
   '97000000-0000-0000-0000-000000000011',NULL,
   '97000000-0000-0000-0000-000000000021','Pet RPC','cachorro','médio',
   'PET_ALERT_SENTINEL_970_PRIVATE_ONLY','true'::boolean
  );
  v_doc:=public.booking_pet_admin_get('97000000-0000-0000-0000-000000000011',v_pet_id);
  IF v_doc->>'care_alerts'<>'PET_ALERT_SENTINEL_970_PRIVATE_ONLY' OR v_doc->>'customer_id'<>'97000000-0000-0000-0000-000000000021' THEN
    RAISE EXCEPTION 'FAIL: store owner did not read the saved pet/alert';
  END IF;
  v_list:=public.booking_pet_admin_list('97000000-0000-0000-0000-000000000011','97000000-0000-0000-0000-000000000021',false);
  IF jsonb_array_length(v_list)<>1 OR v_list->0->>'care_alerts'<>'PET_ALERT_SENTINEL_970_PRIVATE_ONLY' THEN
    RAISE EXCEPTION 'FAIL: owner list did not return pet and alert';
  END IF;

  PERFORM public.booking_pet_admin_save(
   '97000000-0000-0000-0000-000000000011',v_pet_id,
   '97000000-0000-0000-0000-000000000021','Pet RPC editado','cachorro','grande',
   'PET_ALERT_SENTINEL_970_PRIVATE_EDITED',true
  );
  v_doc:=public.booking_pet_admin_get('97000000-0000-0000-0000-000000000011',v_pet_id);
  IF v_doc->>'name'<>'Pet RPC editado' OR v_doc->>'care_alerts'<>'PET_ALERT_SENTINEL_970_PRIVATE_EDITED' THEN
    RAISE EXCEPTION 'FAIL: edit did not update pet fields';
  END IF;
  -- Positive: store staff admin can access the owning store's pet.
  PERFORM set_config('request.jwt.claim.sub','97000000-0000-0000-0000-000000000002',true);
  v_doc:=public.booking_pet_admin_get('97000000-0000-0000-0000-000000000011',v_pet_id);
  IF v_doc->>'care_alerts'<>'PET_ALERT_SENTINEL_970_PRIVATE_EDITED' THEN
    RAISE EXCEPTION 'FAIL: same-store admin could not read pet alert';
  END IF;

  -- Negative: another store's owner cannot get/list/edit this store's pet.
  PERFORM set_config('request.jwt.claim.sub','97000000-0000-0000-0000-000000000003',true);
  v_rejected:=false;
  BEGIN
    PERFORM public.booking_pet_admin_get('97000000-0000-0000-0000-000000000011',v_pet_id);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message=MESSAGE_TEXT;
    IF v_message NOT LIKE 'Acesso restrito%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'FAIL: other-store owner read pet alert'; END IF;
  v_rejected:=false;
  BEGIN
    PERFORM public.booking_pet_admin_list('97000000-0000-0000-0000-000000000011',NULL,false);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message=MESSAGE_TEXT;
    IF v_message NOT LIKE 'Acesso restrito%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'FAIL: other-store owner listed pets'; END IF;
  v_rejected:=false;
  BEGIN
    PERFORM public.booking_pet_admin_save('97000000-0000-0000-0000-000000000011',v_pet_id,
      '97000000-0000-0000-0000-000000000021','Tampered','cachorro',NULL,'forbidden',true);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message=MESSAGE_TEXT;
    IF v_message NOT LIKE 'Acesso restrito%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'FAIL: other-store owner edited pet'; END IF;

  -- Negative: authenticated but non-member customer/tutor cannot read pet data.
  PERFORM set_config('request.jwt.claim.sub','97000000-0000-0000-0000-000000000004',true);
  v_rejected:=false;
  BEGIN
    PERFORM public.booking_pet_admin_get('97000000-0000-0000-0000-000000000011',v_pet_id);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message=MESSAGE_TEXT;
    IF v_message NOT LIKE 'Acesso restrito%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'FAIL: non-member tutor read pet alert'; END IF;

  RAISE NOTICE 'PASS: same-store owner/admin create, edit, list and get; other-store and non-member denied.';
END $$;

RESET ROLE;
DO $$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM public.booking_pet_audit_events e
    WHERE e.store_id='97000000-0000-0000-0000-000000000011'
      AND e.actor_id='97000000-0000-0000-0000-000000000001'
      AND e.event_type='created' AND e.details->'fields' ? 'care_alerts') THEN
    RAISE EXCEPTION 'FAIL: create audit event missing actor/field';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.booking_pet_audit_events e
    WHERE e.store_id='97000000-0000-0000-0000-000000000011'
      AND e.actor_id='97000000-0000-0000-0000-000000000001'
      AND e.event_type='updated' AND e.details->'fields' ? 'care_alerts') THEN
    RAISE EXCEPTION 'FAIL: update audit event missing actor/field';
  END IF;
  IF EXISTS(SELECT 1 FROM public.platform_admins WHERE user_id='97000000-0000-0000-0000-000000000001') THEN
    RAISE EXCEPTION 'FAIL: temporary platform admin fixture was not removed';
  END IF;
END $$;
SET LOCAL ROLE anon;
DO $$
DECLARE v_rejected boolean; v_msg text;
BEGIN
  v_rejected:=false;
  BEGIN PERFORM public.booking_pet_admin_get('97000000-0000-0000-0000-000000000011','97000000-0000-0000-0000-000000000031');
  EXCEPTION WHEN insufficient_privilege THEN v_rejected:=true; END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'FAIL: anon invoked pet get RPC'; END IF;

  v_rejected:=false;
  BEGIN PERFORM public.booking_pet_admin_list('97000000-0000-0000-0000-000000000011',NULL,false);
  EXCEPTION WHEN insufficient_privilege THEN v_rejected:=true; END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'FAIL: anon invoked pet list RPC'; END IF;

  v_rejected:=false;
  BEGIN PERFORM public.booking_pet_admin_save('97000000-0000-0000-0000-000000000011',NULL,
    '97000000-0000-0000-0000-000000000021','Visitor','cachorro',NULL,'forbidden',true);
  EXCEPTION WHEN insufficient_privilege THEN v_rejected:=true; END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'FAIL: anon invoked pet save RPC'; END IF;
END $$;
DO $$
DECLARE v_catalog jsonb; v_slots jsonb;
BEGIN
  -- Recheck the existing public routes using the exact alert sentinel saved by the admin RPC.
  v_catalog:=public.booking_public_get_catalog('pet-rpc-test-a');
  IF position('PET_ALERT_SENTINEL_970_PRIVATE_EDITED' in v_catalog::text)>0
     OR v_catalog ? 'pets' OR v_catalog ? 'care_alerts' THEN
    RAISE EXCEPTION 'FAIL: pet alert leaked through public catalog';
  END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(s)),'[]'::jsonb) INTO v_slots
  FROM public.booking_public_list_slots(
    'pet-rpc-test-a','97000000-0000-0000-0000-000000000051',
    (now() AT TIME ZONE 'America/Sao_Paulo')::date+3,
    '97000000-0000-0000-0000-000000000061'
  ) s;
  IF position('PET_ALERT_SENTINEL_970_PRIVATE_EDITED' in v_slots::text)>0 THEN
    RAISE EXCEPTION 'FAIL: pet alert leaked through public availability';
  END IF;
  IF jsonb_array_length(v_slots)<1 THEN
    RAISE EXCEPTION 'FAIL: public availability fixture produced no slots';
  END IF;
  IF has_function_privilege('anon','public.booking_pet_admin_save(uuid,uuid,uuid,text,text,text,text,boolean)','EXECUTE')
     OR has_function_privilege('anon','public.booking_pet_admin_list(uuid,uuid,boolean)','EXECUTE')
     OR has_function_privilege('anon','public.booking_pet_admin_get(uuid,uuid)','EXECUTE')
     OR has_table_privilege('anon','public.booking_pets','SELECT') THEN
    RAISE EXCEPTION 'FAIL: anon has direct pet RPC or table access';
  END IF;
  RAISE NOTICE 'PASS: sentinel absent from public catalog and public availability; anon denied pet RPC/table access.';
END $$;
SELECT 'PASS: pet RPC save/edit/list/get, same-store access, cross-store and non-member denial, audit, public leak checks, anon restrictions.' AS stage2_test_result;
ROLLBACK;
