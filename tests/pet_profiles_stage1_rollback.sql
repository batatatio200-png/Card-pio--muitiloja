-- TEST project only. Requires 093_pet_profiles_stage1.draft.sql to be applied to the isolated TEST database first.
-- Synthetic owners, shops, clients, pets, appointment, and audit row only; the whole test rolls back.
BEGIN;

INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
VALUES
 ('93000000-0000-0000-0000-000000000001','authenticated','authenticated','pet-stage1-owner-a@example.invalid','',now(),'{}','{}',now(),now()),
 ('93000000-0000-0000-0000-000000000002','authenticated','authenticated','pet-stage1-owner-b@example.invalid','',now(),'{}','{}',now(),now());

INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published)
VALUES
 ('93000000-0000-0000-0000-000000000011','Pet Stage1 Test A','pet-stage1-test-a','93000000-0000-0000-0000-000000000001','approved','salon',false),
 ('93000000-0000-0000-0000-000000000012','Pet Stage1 Test B','pet-stage1-test-b','93000000-0000-0000-0000-000000000002','approved','salon',false);

INSERT INTO public.store_members(store_id,user_id,role) VALUES
 ('93000000-0000-0000-0000-000000000011','93000000-0000-0000-0000-000000000001','owner'),
 ('93000000-0000-0000-0000-000000000012','93000000-0000-0000-0000-000000000002','owner')
ON CONFLICT DO NOTHING;

INSERT INTO public.booking_customers(id,store_id,display_name,phone,phone_digits,email)
VALUES
 ('93000000-0000-0000-0000-000000000021','93000000-0000-0000-0000-000000000011','Tutor A','11990000001','11990000001',null),
 ('93000000-0000-0000-0000-000000000022','93000000-0000-0000-0000-000000000012','Tutor B','11990000002','11990000002',null);

INSERT INTO public.booking_pets(id,store_id,customer_id,name,species,size_label,care_alerts)
VALUES
 ('93000000-0000-0000-0000-000000000031','93000000-0000-0000-0000-000000000011','93000000-0000-0000-0000-000000000021','Pet A','cachorro','médio','Tutor relata sensibilidade a shampoo X.'),
 ('93000000-0000-0000-0000-000000000032','93000000-0000-0000-0000-000000000012','93000000-0000-0000-0000-000000000022','Pet B','gato','pequeno',null);

INSERT INTO public.booking_pet_audit_events(id,store_id,pet_id,customer_id,actor_id,event_type,details)
VALUES
 ('93000000-0000-0000-0000-000000000041','93000000-0000-0000-0000-000000000011','93000000-0000-0000-0000-000000000031','93000000-0000-0000-0000-000000000021','93000000-0000-0000-0000-000000000001','created','{"fixture":true}');

DO $$
DECLARE rejected boolean;
BEGIN
 IF has_table_privilege('anon','public.booking_pets','SELECT')
    OR has_table_privilege('authenticated','public.booking_pets','SELECT')
    OR has_table_privilege('authenticated','public.booking_pets','INSERT')
    OR has_table_privilege('authenticated','public.booking_pet_audit_events','SELECT') THEN
  RAISE EXCEPTION 'FAIL: pet profiles or audit events expose direct table access';
 END IF;
 IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.booking_pets'::regclass)
    OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.booking_pet_audit_events'::regclass) THEN
  RAISE EXCEPTION 'FAIL: row-level security is not enabled';
 END IF;

 rejected:=false;
 BEGIN
  INSERT INTO public.booking_pets(id,store_id,customer_id,name,species)
  VALUES ('93000000-0000-0000-0000-000000000033','93000000-0000-0000-0000-000000000011',
   '93000000-0000-0000-0000-000000000022','Invalid cross-store pet','cachorro');
 EXCEPTION WHEN foreign_key_violation THEN rejected:=true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'FAIL: pet profile accepted a customer from another store'; END IF;

 INSERT INTO public.booking_services(id,store_id,name,booking_kind,duration_minutes,price_cents,deposit_cents,is_active)
 VALUES ('93000000-0000-0000-0000-000000000051','93000000-0000-0000-0000-000000000011','Banho fixture','appointment',30,1000,0,true);

 rejected:=false;
 BEGIN
  INSERT INTO public.service_bookings(id,store_id,customer_id,service_id,pet_id,booking_kind,starts_at,ends_at,service_name_snapshot)
  VALUES ('93000000-0000-0000-0000-000000000061','93000000-0000-0000-0000-000000000011',
   '93000000-0000-0000-0000-000000000021','93000000-0000-0000-0000-000000000051',
   '93000000-0000-0000-0000-000000000032','appointment',now()+interval '1 day',now()+interval '1 day 30 minutes','Banho fixture');
 EXCEPTION WHEN foreign_key_violation THEN rejected:=true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'FAIL: appointment accepted a pet not owned by that appointment customer'; END IF;

 RAISE NOTICE 'PASS: pet profile is store/customer scoped; booking pet link prevents mismatched store or tutor; private tables have RLS and no direct client grants. All fixtures are rolled back.';
END $$;

ROLLBACK;
