-- TEST ONLY: run against isolated Supabase project ejsiymcevzdxeefptvmq.
-- Never execute this fixture against production. All synthetic rows are rolled back.
BEGIN;
DO $test$
DECLARE
  v_user uuid := gen_random_uuid();
  v_cashier uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_store uuid := gen_random_uuid();
  v_other_store uuid := gen_random_uuid();
  v_open_table uuid;
  v_reserved_table uuid;
  v_cashier_table uuid;
  v_order_table uuid;
  v_inactive_table uuid;
  v_arrived_table uuid;
  v_other_table uuid;
  v_reservation_id uuid;
  v_arrived_reservation_id uuid;
  v_unpaid_order_id uuid;
  v_first_order_id uuid;
  v_second_order_id uuid;
  v_blocked boolean;
  v_status text;
  v_res_status text;
BEGIN
  INSERT INTO auth.users (id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_user, 'authenticated', 'authenticated', v_user::text || '@manual-open.test', '', now(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now()),
    (v_cashier, 'authenticated', 'authenticated', v_cashier::text || '@manual-open.test', '', now(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now()),
    (v_other, 'authenticated', 'authenticated', v_other::text || '@manual-open.test', '', now(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now());

  INSERT INTO public.stores (id, name, slug, owner_user_id, is_published, approval_status, table_service_enabled)
  VALUES (v_store, 'Synthetic manual-open test', 'zapia-manual-open-' || v_store::text, v_user, true, 'approved', true),
         (v_other_store, 'Synthetic other-store test', 'zapia-manual-open-other-' || v_other_store::text, v_other, true, 'approved', true);
  -- The signup guard intentionally puts every new store in payment_pending. Temporarily
  -- grant a synthetic platform-admin context only inside this transaction to approve the fixtures.
  INSERT INTO public.platform_admins (user_id) VALUES (v_user);
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_user::text, true);
  UPDATE public.stores SET approval_status='approved', is_published=true, table_service_enabled=true
  WHERE id IN (v_store, v_other_store);
  DELETE FROM public.platform_admins WHERE user_id=v_user;

  -- Store-creation triggers add the owner membership; add only the synthetic cashier.
  INSERT INTO public.store_members (store_id, user_id, role)
  VALUES (v_store, v_cashier, 'cashier');

  INSERT INTO public.store_tables (store_id, table_number, status, is_active)
  VALUES (v_store, 1, 'available', true) RETURNING id INTO v_open_table;
  INSERT INTO public.store_tables (store_id, table_number, status, is_active)
  VALUES (v_store, 2, 'available', true) RETURNING id INTO v_reserved_table;
  INSERT INTO public.store_tables (store_id, table_number, status, is_active)
  VALUES (v_store, 3, 'available', true) RETURNING id INTO v_cashier_table;
  INSERT INTO public.store_tables (store_id, table_number, status, is_active)
  VALUES (v_store, 4, 'available', true) RETURNING id INTO v_order_table;
  INSERT INTO public.store_tables (store_id, table_number, status, is_active)
  VALUES (v_store, 5, 'available', false) RETURNING id INTO v_inactive_table;
  INSERT INTO public.store_tables (store_id, table_number, status, is_active)
  VALUES (v_store, 6, 'available', true) RETURNING id INTO v_arrived_table;
  INSERT INTO public.store_tables (store_id, table_number, status, is_active)
  VALUES (v_other_store, 1, 'available', true) RETURNING id INTO v_other_table;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_user::text, true);
  IF public.open_store_table(v_open_table) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Owner open did not return true';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.store_tables WHERE id=v_open_table AND status='occupied' AND occupied_since IS NOT NULL) THEN
    RAISE EXCEPTION 'Owner open did not set occupied state/time';
  END IF;
  IF public.open_store_table(v_open_table) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Idempotent retry did not return true';
  END IF;

  -- The very first order must be accepted after the attendant has opened the table;
  -- subsequent orders remain part of that same occupied session.
  INSERT INTO public.orders
    (store_id, order_number, customer_name, customer_phone, status, payment_method,
     payment_status, fulfillment, table_number, subtotal, delivery_fee, discount, total)
  VALUES (v_store, floor(random()*1000000000)::bigint, 'Synthetic first table order', '0000000000',
    'new', 'cash', 'pending', 'table', '1', 10, 0, 0, 10)
  RETURNING id INTO v_first_order_id;
  IF NOT EXISTS (SELECT 1 FROM public.orders WHERE id=v_first_order_id AND table_id=v_open_table)
     OR NOT EXISTS (SELECT 1 FROM public.store_tables WHERE id=v_open_table AND status='occupied') THEN
    RAISE EXCEPTION 'First order was not attached to the already-open table';
  END IF;
  INSERT INTO public.orders
    (store_id, order_number, customer_name, customer_phone, status, payment_method,
     payment_status, fulfillment, table_number, subtotal, delivery_fee, discount, total)
  VALUES (v_store, floor(random()*1000000000)::bigint, 'Synthetic second table order', '0000000000',
    'new', 'cash', 'pending', 'table', '1', 5, 0, 0, 5)
  RETURNING id INTO v_second_order_id;
  IF NOT EXISTS (SELECT 1 FROM public.orders WHERE id=v_second_order_id AND table_id=v_open_table)
     OR (SELECT count(*) FROM public.orders WHERE table_id=v_open_table AND status<>'cancelled') <> 2 THEN
    RAISE EXCEPTION 'A later order did not accumulate in the occupied table session';
  END IF;
  v_blocked := false;
  BEGIN
    PERFORM public.close_store_table(v_open_table);
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'Ainda há pedido sem pagamento confirmado%' THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked OR NOT EXISTS (SELECT 1 FROM public.store_tables WHERE id=v_open_table AND status='occupied') THEN
    RAISE EXCEPTION 'Existing unpaid-order close safeguard was not preserved';
  END IF;

  INSERT INTO public.store_table_reservations
    (store_id, table_id, slot_start, slot_end, party_size, customer_name, customer_phone, status)
  VALUES (v_store, v_reserved_table, now()+interval '15 minutes', now()+interval '105 minutes', 2,
    'Synthetic reservation', '0000000000', 'confirmed')
  RETURNING id INTO v_reservation_id;
  v_blocked := false;
  BEGIN
    PERFORM public.open_store_table(v_reserved_table);
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'Esta mesa tem reserva ativa%' THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Active reservation did not block manual open'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.store_tables WHERE id=v_reserved_table AND status='available')
     OR NOT EXISTS (SELECT 1 FROM public.store_table_reservations WHERE id=v_reservation_id AND status='confirmed') THEN
    RAISE EXCEPTION 'Reservation conflict changed the table or reservation';
  END IF;

  INSERT INTO public.store_table_reservations
    (store_id, table_id, slot_start, slot_end, party_size, customer_name, customer_phone, status, arrived_at)
  VALUES (v_store, v_arrived_table, now()-interval '5 minutes', now()+interval '85 minutes', 2,
    'Synthetic arrived reservation', '0000000000', 'arrived', now())
  RETURNING id INTO v_arrived_reservation_id;
  v_blocked := public.open_store_table(v_arrived_table);
  IF v_blocked IS DISTINCT FROM true THEN RAISE EXCEPTION 'Arrived reservation manual open did not return true'; END IF;
  SELECT status INTO v_status FROM public.store_tables WHERE id=v_arrived_table;
  IF v_status <> 'occupied' THEN RAISE EXCEPTION 'Arrived reservation did not set table occupied: %', v_status; END IF;
  SELECT status INTO v_res_status FROM public.store_table_reservations WHERE id=v_arrived_reservation_id;
  IF v_res_status <> 'arrived' THEN RAISE EXCEPTION 'Opening changed arrived reservation status: %', v_res_status; END IF;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_cashier::text, true);
  IF public.open_store_table(v_cashier_table) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Cashier open did not return true';
  END IF;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_user::text, true);
  v_blocked := false;
  BEGIN
    PERFORM public.open_store_table(v_other_table);
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'Mesa não encontrada ou sem permissão%' THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Cross-store table access was not rejected'; END IF;

  v_blocked := false;
  BEGIN
    PERFORM public.open_store_table(v_inactive_table);
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'Mesa ativa não encontrada%' THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Inactive table was not rejected'; END IF;

  INSERT INTO public.orders
    (store_id, order_number, customer_name, customer_phone, status, payment_method,
     payment_status, fulfillment, table_number, subtotal, delivery_fee, discount, total)
  VALUES (v_store, (floor(random()*1000000000)::bigint), 'Synthetic unpaid order', '0000000000',
    'new', 'cash', 'pending', 'table', '4', 10, 0, 0, 10)
  RETURNING id INTO v_unpaid_order_id;
  UPDATE public.store_tables SET status='available' WHERE id=v_order_table;
  v_blocked := false;
  BEGIN
    PERFORM public.open_store_table(v_order_table);
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'Há pedido sem pagamento confirmado%' THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Existing unpaid order did not block manual open'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.store_tables WHERE id=v_order_table AND status='available') THEN
    RAISE EXCEPTION 'Unpaid-order rejection changed table status';
  END IF;

  IF pg_catalog.has_function_privilege('anon', 'public.open_store_table(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous execute privilege was not revoked';
  END IF;
  IF NOT pg_catalog.has_function_privilege('authenticated', 'public.open_store_table(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Authenticated execute privilege was not granted';
  END IF;

  RAISE NOTICE 'PASS: owner/cashier open, occupied timestamp, retry idempotency, first and later orders, close safeguards, pending/confirmed reservation block, arrived reservation service without mutation, cross-store denial, inactive-table denial, unpaid-order denial, and RPC grants';
END;
$test$;
ROLLBACK;
SELECT 'PASS: synthetic runtime assertions completed; transaction rolled back' AS result;
