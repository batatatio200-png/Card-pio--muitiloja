-- Run only after applying 097_appointments_only_business_model.draft.sql in TEST,
-- with the unified booking core already present. All state is rolled back.
BEGIN;

INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
VALUES ('30970000-0000-0000-0000-000000000001','authenticated','authenticated','appointments-only-test@example.invalid','',now(),'{}','{}',now(),now());
UPDATE public.platform_settings SET registrations_open=true,setup_fee=1,setup_pix_key='test-only',setup_pix_recipient='test-only',setup_pix_city='SAO PAULO' WHERE id=true;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','30970000-0000-0000-0000-000000000001',true);

DO $$
DECLARE result jsonb; sid uuid; setup jsonb;
BEGIN
  result:=public.request_store('Synthetic Booking Tenant','synthetic-booking-tenant',null,'appointments');
  sid:=(result->>'store_id')::uuid;
  IF result->>'business_model'<>'appointments' THEN RAISE EXCEPTION 'FAIL: model not returned'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.stores WHERE id=sid AND business_model='appointments' AND is_published=false AND approval_status='payment_pending') THEN RAISE EXCEPTION 'FAIL: tenant was not created pending/unpublished'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.store_members WHERE store_id=sid AND user_id=auth.uid() AND role='owner') THEN RAISE EXCEPTION 'FAIL: owner membership missing'; END IF;

  -- The authenticated owner reaches the same tenant-scoped setup API used by the booking panel.
  setup:=public.booking_admin_get_setup(sid);
  IF setup->'settings'->>'timezone'<>'America/Sao_Paulo' THEN RAISE EXCEPTION 'FAIL: booking setup unavailable for appointments-only tenant'; END IF;

  -- Accidental catalog publication must fail at the database trigger.
  BEGIN
    UPDATE public.stores SET is_published=true WHERE id=sid;
    RAISE EXCEPTION 'FAIL: appointments-only tenant published a catalog';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='FAIL: appointments-only tenant published a catalog' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%não publica catálogo%' THEN RAISE; END IF;
  END;
END $$;

RESET ROLE;
SELECT 'PASS appointments-only onboarding, owner membership, shared booking setup, unpublished tenant; ROLLBACK' AS result;
ROLLBACK;
