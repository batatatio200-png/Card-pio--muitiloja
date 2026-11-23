-- Isolated runtime test for migration 077. Run ONLY against project ejsiymcevzdxeefptvmq.
-- All rows are synthetic; this transaction must end in ROLLBACK even on success.
BEGIN;
SET LOCAL session_replication_role = replica;

INSERT INTO public.stores
  (id,name,slug,owner_user_id,is_published,approval_status,is_open)
VALUES
  ('77000000-0000-4000-8000-000000000001','Synthetic QR Coast','test-qr-coast','77000000-0000-4000-8000-000000000099',true,'approved',true),
  ('77000000-0000-4000-8000-000000000002','Synthetic Linked Nearby','test-linked-nearby','77000000-0000-4000-8000-000000000099',true,'approved',true),
  ('77000000-0000-4000-8000-000000000003','Synthetic Unpublished','test-unpublished','77000000-0000-4000-8000-000000000099',false,'approved',true),
  ('77000000-0000-4000-8000-000000000004','Synthetic Missing Origin','test-missing-origin','77000000-0000-4000-8000-000000000099',true,'approved',true),
  ('77000000-0000-4000-8000-000000000005','Synthetic Suzano Pin','test-qr-suzano','77000000-0000-4000-8000-000000000099',true,'approved',true);

INSERT INTO public.store_locations(store_id,latitude,longitude,city,neighborhood) VALUES
  ('77000000-0000-4000-8000-000000000001',-23.854000,-46.138000,'Bertioga','Praia'),
  ('77000000-0000-4000-8000-000000000002',-23.855000,-46.138000,'Bertioga','Centro'),
  ('77000000-0000-4000-8000-000000000003',-23.854100,-46.138100,'Bertioga','Oculto'),
  ('77000000-0000-4000-8000-000000000005',-23.544000,-46.311000,'Suzano','Centro');

INSERT INTO public.partner_profiles
  (id,store_id,category,title,description,city,neighborhood,is_active,entry_contexts,welcome_featured,welcome_feature_priority,welcome_feature_note,approval_status)
VALUES
  ('77000000-0000-4000-8000-000000000101','77000000-0000-4000-8000-000000000002','lazer','Linked synthetic partner','Inherits its published store pin.','Bertioga','Centro',true,ARRAY['general'],false,0,'','approved'),
  ('77000000-0000-4000-8000-000000000102','77000000-0000-4000-8000-000000000003','outro','Unpublished synthetic partner','Must not be returned.','Bertioga','Oculto',true,ARRAY['general'],false,0,'','approved'),
  ('77000000-0000-4000-8000-000000000103','77000000-0000-4000-8000-000000000001','outro','Pending synthetic partner','Must stay hidden until platform review.','Bertioga','Praia',true,ARRAY['general'],true,0,'','pending');

INSERT INTO public.external_partner_profiles
  (id,owner_user_id,title,description,category,city,neighborhood,latitude,longitude,destination_url,is_active,approval_status)
VALUES
  ('77000000-0000-4000-8000-000000000201','77000000-0000-4000-8000-000000000099','External synthetic partner','Uses its own saved pin.','outro','Bertioga','Praia',-23.856000,-46.139000,'https://example.com/synthetic',true,'approved'),
  ('77000000-0000-4000-8000-000000000202','77000000-0000-4000-8000-000000000099','Pending synthetic partner','Must not be returned.','outro','Bertioga','Praia',-23.855000,-46.138000,NULL,true,'pending'),
  ('77000000-0000-4000-8000-000000000203','77000000-0000-4000-8000-000000000099','Inactive synthetic partner','Must not be returned.','outro','Bertioga','Praia',-23.855000,-46.138000,NULL,false,'approved');

INSERT INTO public.store_qr_origins
  (store_id,origin_key,label,latitude,longitude,city,neighborhood,is_active)
VALUES
  ('77000000-0000-4000-8000-000000000005','test-beach-pin','Synthetic beach pin',-23.854000,-46.138000,'Bertioga','Praia',true),
  ('77000000-0000-4000-8000-000000000001','test-no-coordinate-pin','Synthetic unconfigured pin',NULL,NULL,NULL,NULL,true);

-- Exercise both store owner and explicit admin membership; a partner/nonmember must remain denied.
INSERT INTO public.store_members(store_id,user_id,role) VALUES
  ('77000000-0000-4000-8000-000000000001','77000000-0000-4000-8000-000000000099','owner'),
  ('77000000-0000-4000-8000-000000000001','77000000-0000-4000-8000-000000000098','admin');

DO $test$
DECLARE
  v_count integer;
  v_catalog_slug text;
  v_city text;
  v_distance numeric;
  v_owner uuid := '77000000-0000-4000-8000-000000000099';
  v_admin uuid := '77000000-0000-4000-8000-000000000098';
  v_other uuid := '77000000-0000-4000-8000-000000000097';
  v_denied boolean := false;
  v_origin_id uuid;
  v_profile_status text;
  v_legacy_definition text;
BEGIN
  SELECT count(*) INTO v_count FROM public.get_qr_nearby_partners('test-qr-coast',NULL,10,12);
  IF v_count <> 2 THEN RAISE EXCEPTION 'Expected exactly linked and external approved results, got %', v_count; END IF;

  SELECT catalog_slug,city,distance_km INTO v_catalog_slug,v_city,v_distance
  FROM public.get_qr_nearby_partners('test-qr-coast',NULL,10,12)
  WHERE partner_type = 'hosted_store';
  IF v_catalog_slug <> 'test-linked-nearby' OR v_distance IS NULL OR v_city <> 'Bertioga' THEN
    RAISE EXCEPTION 'Linked partner did not inherit its published store location/slug';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.get_qr_nearby_partners('test-qr-coast',NULL,10,12)
    WHERE partner_type = 'external' AND destination_url = 'https://example.com/synthetic'
      AND distance_km IS NOT NULL
  ) THEN RAISE EXCEPTION 'External partner did not use its own saved coordinate'; END IF;

  IF (SELECT count(*) FROM public.get_qr_nearby_partners('test-qr-suzano','test-beach-pin',10,12)) <> 2 THEN
    RAISE EXCEPTION 'Explicit QR pin was not used as the discovery anchor';
  END IF;
  IF (SELECT count(*) FROM public.get_qr_nearby_partners('test-qr-coast','unknown-pin',10,12)) <> 0
     OR (SELECT count(*) FROM public.get_qr_nearby_partners('test-qr-coast','test-no-coordinate-pin',10,12)) <> 0
     OR (SELECT count(*) FROM public.get_qr_nearby_partners('test-missing-origin',NULL,10,12)) <> 0 THEN
    RAISE EXCEPTION 'Missing or invalid QR origin must return no results';
  END IF;

  IF has_table_privilege('anon','public.partner_profiles','SELECT')
     OR has_table_privilege('anon','public.external_partner_profiles','SELECT')
     OR has_table_privilege('anon','public.store_locations','SELECT')
     OR has_table_privilege('anon','public.store_qr_origins','SELECT') THEN
    RAISE EXCEPTION 'Anonymous direct table SELECT must be denied';
  END IF;
  IF NOT has_function_privilege('anon','public.get_qr_nearby_partners(text,text,numeric,integer)','EXECUTE') THEN
    RAISE EXCEPTION 'The narrow public proximity RPC must be executable by anon';
  END IF;
  IF EXISTS (SELECT 1 FROM public.get_public_partner_guide(NULL,NULL,NULL,NULL,NULL) WHERE title='Pending synthetic partner')
     OR EXISTS (SELECT 1 FROM public.get_featured_partner_for_entry('general') WHERE title='Pending synthetic partner') THEN
    RAISE EXCEPTION 'A pending profile leaked through an existing public partner-guide RPC';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.get_public_partner_guide(NULL,NULL,NULL,NULL,NULL)
    WHERE title='Linked synthetic partner' AND catalog_url='/web.html?loja=test-linked-nearby'
  ) THEN RAISE EXCEPTION 'Legacy guide did not derive hosted catalog link from published slug'; END IF;
  v_legacy_definition := pg_get_functiondef('public.get_public_partner_guide(text,text,integer,numeric)'::regprocedure);
  IF position('pp.approval_status = ''approved''' IN v_legacy_definition) = 0 THEN
    RAISE EXCEPTION 'The four-argument guide overload was not tightened';
  END IF;
  IF pg_get_function_result('public.get_qr_nearby_partners(text,text,numeric,integer)'::regprocedure)
       NOT LIKE '%partner_type text, name text, description text, category text, city text, neighborhood text, cover_url text, catalog_slug text, destination_url text, promo_text text, distance_km numeric%' THEN
    RAISE EXCEPTION 'Public proximity return contract changed unexpectedly';
  END IF;

  PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
  PERFORM public.set_store_location('77000000-0000-4000-8000-000000000001',-23.853,-46.137,'Bertioga','Orla');
  IF NOT EXISTS (SELECT 1 FROM public.store_locations WHERE store_id='77000000-0000-4000-8000-000000000001' AND city='Bertioga')
     OR NOT EXISTS (SELECT 1 FROM public.get_store_location_for_owner('77000000-0000-4000-8000-000000000001') WHERE city='Bertioga') THEN
    RAISE EXCEPTION 'Store owner could not save/read the private store anchor';
  END IF;
  v_origin_id := public.save_store_qr_origin(
    '77000000-0000-4000-8000-000000000001','test-saved-pin','Saved synthetic QR pin',
    -23.854,-46.138,'Bertioga','Praia',true
  );
  IF NOT EXISTS (SELECT 1 FROM public.store_qr_origins WHERE id=v_origin_id AND origin_key='test-saved-pin')
     OR NOT EXISTS (SELECT 1 FROM public.get_store_qr_origins_for_owner('77000000-0000-4000-8000-000000000001') WHERE origin_key='test-saved-pin') THEN
    RAISE EXCEPTION 'Store owner could not save/read a QR pin';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',v_admin::text,true);
  PERFORM public.set_store_location('77000000-0000-4000-8000-000000000001',-23.852,-46.136,'Bertioga','Admin point');
  IF NOT EXISTS (SELECT 1 FROM public.get_store_location_for_owner('77000000-0000-4000-8000-000000000001') WHERE neighborhood='Admin point') THEN
    RAISE EXCEPTION 'Authorized store admin could not edit/read store location';
  END IF;
  v_origin_id := public.save_store_qr_origin(
    '77000000-0000-4000-8000-000000000001','test-admin-pin','Admin synthetic QR pin',
    -23.852,-46.136,'Bertioga','Admin point',true
  );
  IF NOT EXISTS (SELECT 1 FROM public.get_store_qr_origins_for_owner('77000000-0000-4000-8000-000000000001') WHERE origin_key='test-admin-pin') THEN
    RAISE EXCEPTION 'Authorized store admin could not save/read a QR pin';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
  v_profile_status := public.update_external_partner_profile(
    '77000000-0000-4000-8000-000000000201','External synthetic partner','Own location changed in test',
    'outro','Bertioga','Praia',-23.857,-46.140,NULL,'Synthetic promotion','https://example.com/synthetic'
  );
  IF v_profile_status <> 'pending_review'
     OR NOT EXISTS (SELECT 1 FROM public.external_partner_profiles WHERE id='77000000-0000-4000-8000-000000000201'
       AND latitude=-23.857 AND longitude=-46.140 AND approval_status='pending' AND NOT is_active) THEN
    RAISE EXCEPTION 'External owner location edit did not update only its own profile and requeue review';
  END IF;

  PERFORM set_config('request.jwt.claim.sub',v_other::text,true);
  v_denied := false;
  BEGIN
    PERFORM public.set_store_location('77000000-0000-4000-8000-000000000001',-23.8,-46.1,'Other City','Main');
  EXCEPTION WHEN OTHERS THEN v_denied := true;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'A different account changed the store location'; END IF;
  v_denied := false;
  BEGIN
    PERFORM 1 FROM public.get_store_location_for_owner('77000000-0000-4000-8000-000000000001');
  EXCEPTION WHEN OTHERS THEN v_denied := true;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'A different account read a private store location'; END IF;
  v_denied := false;
  BEGIN
    PERFORM public.update_external_partner_profile(
      '77000000-0000-4000-8000-000000000201','Unauthorized edit','',
      'outro','Bertioga','Praia',-23.857,-46.140,NULL,'','https://example.com/synthetic'
    );
  EXCEPTION WHEN OTHERS THEN v_denied := true;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'A different account changed an external partner profile'; END IF;
END;
$test$;

ROLLBACK;
