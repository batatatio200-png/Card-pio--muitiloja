-- Owner/admin RPC runtime test. Run ONLY on isolated project ejsiymcevzdxeefptvmq.
-- Synthetic store/member/origin fixtures are all removed by the required ROLLBACK.
BEGIN;
SET LOCAL session_replication_role = replica;

INSERT INTO public.stores
  (id, name, slug, owner_user_id, is_published, approval_status, is_open)
VALUES
  ('78100000-0000-4000-8000-000000000001', 'Synthetic QR owner test', 'test-origin-owner-781', '78100000-0000-4000-8000-000000000099', false, 'approved', true);
INSERT INTO public.store_members(store_id, user_id, role) VALUES
  ('78100000-0000-4000-8000-000000000001', '78100000-0000-4000-8000-000000000099', 'owner'),
  ('78100000-0000-4000-8000-000000000001', '78100000-0000-4000-8000-000000000098', 'admin');

DO $test$
DECLARE
  v_id uuid;
  v_denied boolean;
BEGIN
  IF has_function_privilege('anon', 'public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,boolean)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.get_store_qr_origins_for_owner(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous role must not execute owner QR RPCs';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,boolean)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.get_store_qr_origins_for_owner(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Authenticated role must execute owner QR RPCs';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', '78100000-0000-4000-8000-000000000099', true);
  v_id := public.save_store_qr_origin(
    '78100000-0000-4000-8000-000000000001', 'loja', 'Synthetic QR owner test',
    -23.550500, -46.633300, 'Test city', 'Test neighborhood', true
  );
  IF v_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.get_store_qr_origins_for_owner('78100000-0000-4000-8000-000000000001')
    WHERE origin_key='loja' AND latitude=-23.550500 AND longitude=-46.633300
      AND city='Test city' AND neighborhood='Test neighborhood' AND is_active
  ) THEN
    RAISE EXCEPTION 'Store owner could not save/read the synthetic QR origin';
  END IF;

  -- Admin role is authorized by the same owner/admin predicate.
  PERFORM set_config('request.jwt.claim.sub', '78100000-0000-4000-8000-000000000098', true);
  PERFORM public.save_store_qr_origin(
    '78100000-0000-4000-8000-000000000001', 'loja', 'Synthetic admin edit',
    -23.551000, -46.634000, 'Test city', 'Test neighborhood', true
  );
  IF NOT EXISTS (
    SELECT 1 FROM public.get_store_qr_origins_for_owner('78100000-0000-4000-8000-000000000001')
    WHERE origin_key='loja' AND label='Synthetic admin edit' AND latitude=-23.551000
  ) THEN RAISE EXCEPTION 'Store admin could not update/read the synthetic QR origin'; END IF;

  -- A different authenticated user cannot read or modify the store's origin.
  PERFORM set_config('request.jwt.claim.sub', '78100000-0000-4000-8000-000000000097', true);
  v_denied := false;
  BEGIN
    PERFORM public.save_store_qr_origin(
      '78100000-0000-4000-8000-000000000001', 'loja', 'Unauthorized edit',
      -23.552000, -46.635000, NULL, NULL, true
    );
  EXCEPTION WHEN OTHERS THEN v_denied := true;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Non-member changed the synthetic QR origin'; END IF;
  v_denied := false;
  BEGIN
    PERFORM 1 FROM public.get_store_qr_origins_for_owner('78100000-0000-4000-8000-000000000001');
  EXCEPTION WHEN OTHERS THEN v_denied := true;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Non-member read the synthetic QR origin'; END IF;

  -- Both coordinates must be valid as a pair and within earth bounds.
  PERFORM set_config('request.jwt.claim.sub', '78100000-0000-4000-8000-000000000099', true);
  v_denied := false;
  BEGIN
    PERFORM public.save_store_qr_origin(
      '78100000-0000-4000-8000-000000000001', 'bad-pair', 'Invalid pair',
      -23.55, NULL, NULL, NULL, true
    );
  EXCEPTION WHEN OTHERS THEN v_denied := true;
  END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Invalid coordinate pair was accepted'; END IF;
END;
$test$;

ROLLBACK;
