-- Synthetic database-auth runtime test in TEST only. Claims are mocked, not real Auth sessions.
-- All fixture rows and test stores are inside this transaction and rolled back; no Auth API/email/payment is used.
BEGIN;
SELECT set_config('request.jwt.claim.sub','e5110000-0000-4000-8000-000000000001',true);
INSERT INTO auth.users(id,aud,role,email,email_confirmed_at,created_at,updated_at,raw_app_meta_data,raw_user_meta_data,is_super_admin,is_sso_user,is_anonymous)
VALUES
 ('e5110000-0000-4000-8000-000000000001','authenticated','authenticated','sublicense-root-a@example.invalid',now(),now(),now(),'{}','{}',false,false,false),
 ('e5110000-0000-4000-8000-000000000002','authenticated','authenticated','sublicense-child-a@example.invalid',now(),now(),now(),'{}','{}',false,false,false),
 ('e5110000-0000-4000-8000-000000000003','authenticated','authenticated','sublicense-root-b@example.invalid',now(),now(),now(),'{}','{}',false,false,false),
 ('e5110000-0000-4000-8000-000000000004','authenticated','authenticated','sublicense-child-b@example.invalid',now(),now(),now(),'{}','{}',false,false,false);
INSERT INTO public.regional_master_grants(id,regional_user_id,regional_email,capabilities,store_license_quota,stores_consumed,status,created_by)
VALUES
 ('e5110000-0000-4000-8000-000000000101','e5110000-0000-4000-8000-000000000001','sublicense-root-a@example.invalid',ARRAY['catalog_store','catalog_sublicense'],4,0,'active','e5110000-0000-4000-8000-000000000001'),
 ('e5110000-0000-4000-8000-000000000102','e5110000-0000-4000-8000-000000000003','sublicense-root-b@example.invalid',ARRAY['catalog_store','catalog_sublicense'],2,0,'active','e5110000-0000-4000-8000-000000000003');
INSERT INTO public.regional_master_regions(grant_id,boundary_type,center_latitude,center_longitude,radius_meters,polygon_lat_lon,updated_by)
VALUES
 ('e5110000-0000-4000-8000-000000000101','polygon',NULL,NULL,NULL,'[[-1,-1],[-1,1],[1,1],[1,-1]]'::jsonb,'e5110000-0000-4000-8000-000000000001'),
 ('e5110000-0000-4000-8000-000000000102','circle',0,0,10000,NULL,'e5110000-0000-4000-8000-000000000003');
INSERT INTO public.regional_master_grants(id,regional_user_id,regional_email,capabilities,store_license_quota,stores_consumed,status,created_by,parent_grant_id,note)
VALUES ('e5110000-0000-4000-8000-000000000202','e5110000-0000-4000-8000-000000000004','sublicense-child-b@example.invalid',ARRAY['catalog_store'],1,0,'pending_payment','e5110000-0000-4000-8000-000000000003','e5110000-0000-4000-8000-000000000102','synthetic cross-tenant child');

DO $$
BEGIN
  -- This helper is intentionally not executable by authenticated clients;
  -- exercise polygon geometry as migration owner before testing RPC sessions.
  -- Inherited polygon geofence: inside and boundary-edge points are accepted;
  -- outside points and malformed polygons are rejected at runtime.
  IF NOT public.regional_point_inside_boundary(0,0,'polygon',NULL,NULL,NULL,'[[-1,-1],[-1,1],[1,1],[1,-1]]'::jsonb)
     OR NOT public.regional_point_inside_boundary(0,0.5,'polygon',NULL,NULL,NULL,'[[-1,-1],[-1,1],[1,1],[1,-1]]'::jsonb)
     OR public.regional_point_inside_boundary(1.5,0,'polygon',NULL,NULL,NULL,'[[-1,-1],[-1,1],[1,1],[1,-1]]'::jsonb)
     OR public.regional_point_inside_boundary(0,0,'polygon',NULL,NULL,NULL,'[[0,0],[1,1]]'::jsonb) THEN
    RAISE EXCEPTION 'polygon inside/edge/outside/invalid geofence runtime mismatch';
  END IF;
END;
$$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','e5110000-0000-4000-8000-000000000001',true);
DO $$
DECLARE v_created jsonb; v_child uuid; v_fail boolean:=false; v_store uuid; v_remaining integer; v_list jsonb;
BEGIN
  v_created:=public.client_create_partner_store_grant('e5110000-0000-4000-8000-000000000101','sublicense-child-a@example.invalid',3);
  v_child:=(v_created->>'grant_id')::uuid;
  IF v_child IS NULL OR v_created->>'status'<>'pending_payment' THEN RAISE EXCEPTION 'child grant creation failed'; END IF;
  SELECT (x->>'remaining')::integer,x INTO v_remaining,v_list FROM jsonb_array_elements(public.client_list_partner_store_grants()) x WHERE x->>'grant_id'='e5110000-0000-4000-8000-000000000101';
  IF v_remaining<>1 OR jsonb_array_length(v_list->'children')<>1 OR NOT (v_list->'children' @> jsonb_build_array(jsonb_build_object('grant_id',v_child))) THEN RAISE EXCEPTION 'root quota/list or cross-tenant child-list mismatch after allocation'; END IF;
  v_fail:=false;
  BEGIN PERFORM public.client_create_partner_store_grant('e5110000-0000-4000-8000-000000000101','sublicense-child-b@example.invalid',2); EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
  IF NOT v_fail THEN RAISE EXCEPTION 'over-allocation was not rejected'; END IF;
  IF has_table_privilege(current_user,'public.regional_master_grants','INSERT,UPDATE,DELETE') THEN RAISE EXCEPTION 'authenticated direct grant writes unexpectedly allowed'; END IF;
  v_fail:=false;
  BEGIN PERFORM count(*) FROM public.regional_master_grants; EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
  IF NOT v_fail THEN RAISE EXCEPTION 'authenticated direct grant reads unexpectedly allowed'; END IF;
  v_fail:=false;
  BEGIN UPDATE public.regional_master_grants SET store_license_quota=999 WHERE id='e5110000-0000-4000-8000-000000000202'; EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
  IF NOT v_fail THEN RAISE EXCEPTION 'direct cross-tenant grant update was not rejected'; END IF;
  v_fail:=false;
  BEGIN UPDATE public.regional_master_regions SET center_latitude=30 WHERE grant_id='e5110000-0000-4000-8000-000000000101'; EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
  IF NOT v_fail THEN RAISE EXCEPTION 'direct region boundary update was not rejected'; END IF;
  -- Caller-controlled GUC values must not authorize a raw stores INSERT.
  PERFORM set_config('app.regional_store_create','e5110000-0000-4000-8000-000000000101',true);
  PERFORM set_config('app.regional_store_create_token','e5110000-0000-4000-8000-000000000999',true);
  v_fail:=false;
  BEGIN
    INSERT INTO public.stores(name,slug,owner_user_id,is_published,approval_status)
    VALUES('Synthetic unauthorised store','sublicense-bypass-test','e5110000-0000-4000-8000-000000000001',false,'payment_pending');
  EXCEPTION WHEN OTHERS THEN
    v_fail:=SQLERRM='Conta com licença regional: cadastre lojas somente pelo fluxo autorizado e dentro da quota.';
  END;
  IF NOT v_fail THEN RAISE EXCEPTION 'forged-GUC store INSERT did not hit the regional security guard'; END IF;
  -- Parent has one unreserved slot and creates exactly one store through the RPC.
  PERFORM set_config('request.jwt.claim.sub','e5110000-0000-4000-8000-000000000001',true);
  v_created:=public.regional_master_create_store('e5110000-0000-4000-8000-000000000101','Synthetic Root Store','sublicense-root-store-test',NULL,0,0);
  v_store:=(v_created->>'store_id')::uuid;
  IF v_store IS NULL OR (v_created->>'stores_consumed')::integer<>1 THEN RAISE EXCEPTION 'root store creation did not consume one quota'; END IF;
  SELECT (x->>'remaining')::integer INTO v_remaining FROM jsonb_array_elements(public.client_list_partner_store_grants()) x WHERE x->>'grant_id'='e5110000-0000-4000-8000-000000000101';
  IF v_remaining<>0 THEN RAISE EXCEPTION 'root quota conservation failed after root store'; END IF;
  v_fail:=false;
  BEGIN PERFORM public.regional_master_create_store('e5110000-0000-4000-8000-000000000101','Synthetic Overquota Store','sublicense-root-overquota',NULL,0,0); EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
  IF NOT v_fail THEN RAISE EXCEPTION 'root store creation spent a child-reserved quota slot'; END IF;
  -- Cross-tenant parent cannot activate another distributor's child.
  v_fail:=false;
  BEGIN PERFORM public.client_confirm_partner_store_payment('e5110000-0000-4000-8000-000000000202'); EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
  IF NOT v_fail THEN RAISE EXCEPTION 'cross-tenant child activation was not rejected'; END IF;
  -- Child account cannot self-activate, create a second-level sublicense or mutate another tenant.
  PERFORM set_config('request.jwt.claim.sub','e5110000-0000-4000-8000-000000000002',true);
  v_fail:=false;
  BEGIN PERFORM public.client_confirm_partner_store_payment(v_child); EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
  IF NOT v_fail THEN RAISE EXCEPTION 'child self-activation was not rejected'; END IF;
  PERFORM set_config('request.jwt.claim.sub','e5110000-0000-4000-8000-000000000001',true);
  PERFORM public.client_confirm_partner_store_payment(v_child);
  PERFORM set_config('request.jwt.claim.sub','e5110000-0000-4000-8000-000000000002',true);
  IF NOT public.regional_has_capability(v_child,'catalog_store',NULL) THEN RAISE EXCEPTION 'activated child lacks catalog capability'; END IF;
  IF public.client_list_partner_store_grants()<>'[]'::jsonb THEN RAISE EXCEPTION 'child account leaked a parent or sibling grant list'; END IF;
  v_fail:=false;
  BEGIN PERFORM public.client_create_partner_store_grant(v_child,'sublicense-root-b@example.invalid',1); EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
  IF NOT v_fail THEN RAISE EXCEPTION 'child second-level sublicense was not rejected'; END IF;
  v_fail:=false;
  BEGIN PERFORM public.client_set_partner_store_grant_status('e5110000-0000-4000-8000-000000000202','suspended'); EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
  IF NOT v_fail THEN RAISE EXCEPTION 'cross-tenant child status change was not rejected'; END IF;
  v_created:=public.regional_master_create_store(v_child,'Synthetic Child Store','sublicense-child-store-test',NULL,0,0);
  v_store:=(v_created->>'store_id')::uuid;
  IF v_store IS NULL OR v_created->>'license_status'<>'pending_store_approval' THEN RAISE EXCEPTION 'child store/license creation failed'; END IF;
  IF public.regional_has_capability(v_child,'catalog_store',v_store) THEN RAISE EXCEPTION 'pending store unexpectedly has active regional capability'; END IF;
  v_fail:=false;
  BEGIN PERFORM public.regional_master_create_store(v_child,'Synthetic Outside Store','sublicense-outside-test',NULL,1.5,0); EXCEPTION WHEN OTHERS THEN v_fail:=true; END;
  IF NOT v_fail THEN RAISE EXCEPTION 'child store outside inherited polygon was not rejected'; END IF;
END;
$$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub','e5110000-0000-4000-8000-000000000001',true);
UPDATE public.regional_master_grants SET status='suspended' WHERE id='e5110000-0000-4000-8000-000000000101';
DO $$
BEGIN
  IF (SELECT status FROM public.regional_master_grants WHERE id='e5110000-0000-4000-8000-000000000101')<>'suspended' THEN RAISE EXCEPTION 'root suspension failed'; END IF;
  IF (SELECT status FROM public.regional_master_grants WHERE regional_user_id='e5110000-0000-4000-8000-000000000002')<>'suspended' THEN RAISE EXCEPTION 'root suspension did not cascade to child'; END IF;
END;
$$;
UPDATE public.regional_master_grants SET status='active' WHERE id='e5110000-0000-4000-8000-000000000101';
DO $$
BEGIN
  IF (SELECT status FROM public.regional_master_grants WHERE regional_user_id='e5110000-0000-4000-8000-000000000002')<>'suspended' THEN RAISE EXCEPTION 'root reactivation incorrectly reactivated child'; END IF;
END;
$$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','e5110000-0000-4000-8000-000000000001',true);
DO $$
DECLARE v_child uuid;
BEGIN
  SELECT (child->>'grant_id')::uuid INTO v_child FROM jsonb_array_elements(public.client_list_partner_store_grants()) root, LATERAL jsonb_array_elements(root->'children') child WHERE child->>'email'='sublicense-child-a@example.invalid';
  PERFORM public.client_set_partner_store_grant_status(v_child,'active');
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.client_list_partner_store_grants()) root, LATERAL jsonb_array_elements(root->'children') child WHERE child->>'email'='sublicense-child-a@example.invalid' AND child->>'status'='active') THEN RAISE EXCEPTION 'manual paid-child reactivation failed'; END IF;
  PERFORM set_config('request.jwt.claim.sub','e5110000-0000-4000-8000-000000000002',true);
  IF NOT public.regional_has_capability(v_child,'catalog_store',NULL) THEN RAISE EXCEPTION 'reactivated child capability is unavailable'; END IF;
END;
$$;
ROLLBACK;
