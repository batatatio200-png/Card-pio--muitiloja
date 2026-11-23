-- Draft-only: attendant can open an empty active table before the first order.
-- Never changes reservation records and shares the store advisory lock used by
-- table-order and reservation creation, so checks and the state transition are atomic.
CREATE OR REPLACE FUNCTION public.open_store_table(p_table_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_store_id uuid;
  v_status text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Entre no painel da loja.';
  END IF;

  -- Discover store scope without taking a row lock: the established lock order
  -- is store advisory lock first, then table row lock.
  SELECT t.store_id INTO v_store_id
  FROM public.store_tables t
  WHERE t.id = p_table_id
    AND EXISTS (
      SELECT 1
      FROM public.store_members m
      WHERE m.store_id = t.store_id
        AND m.user_id = auth.uid()
        AND m.role IN ('owner', 'admin', 'cashier')
    );

  IF v_store_id IS NULL THEN
    RAISE EXCEPTION 'Mesa não encontrada ou sem permissão para abri-la.';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_store_id::text, 0)
  );

  SELECT t.status INTO v_status
  FROM public.store_tables t
  JOIN public.stores s ON s.id = t.store_id
  WHERE t.id = p_table_id
    AND t.store_id = v_store_id
    AND t.is_active = true
    AND s.approval_status = 'approved'
    AND s.table_service_enabled = true
    AND EXISTS (
      SELECT 1
      FROM public.store_members m
      WHERE m.store_id = t.store_id
        AND m.user_id = auth.uid()
        AND m.role IN ('owner', 'admin', 'cashier')
    )
  FOR UPDATE OF t;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Mesa ativa não encontrada nesta loja ou atendimento por mesa indisponível.';
  END IF;

  -- A retry after another attendant already opened it is a no-op success.
  IF v_status = 'occupied' THEN
    RETURN true;
  END IF;

  IF v_status <> 'available' THEN
    RAISE EXCEPTION 'Esta mesa não está disponível para abertura.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.orders o
    WHERE o.store_id = v_store_id
      AND o.table_id = p_table_id
      AND o.status <> 'cancelled'
      AND o.payment_status <> 'paid'
  ) THEN
    RAISE EXCEPTION 'Há pedido sem pagamento confirmado nesta mesa; ela não pode ser aberta manualmente.';
  END IF;

  -- Pending and confirmed reservations continue to reserve the table. An
  -- already-arrived reservation is eligible for service, matching the existing
  -- order guard; this function never changes reservation state.
  IF EXISTS (
    SELECT 1
    FROM public.store_table_reservations r
    WHERE r.store_id = v_store_id
      AND r.table_id = p_table_id
      AND r.status IN ('pending', 'confirmed')
      AND r.slot_end > pg_catalog.now()
  ) THEN
    RAISE EXCEPTION 'Esta mesa tem reserva ativa; gerencie a reserva antes de abri-la manualmente.';
  END IF;

  UPDATE public.store_tables t
  SET status = 'occupied'
  WHERE t.id = p_table_id
    AND t.store_id = v_store_id
    AND t.is_active = true
    AND t.status = 'available'
    AND EXISTS (
      SELECT 1
      FROM public.store_members m
      WHERE m.store_id = t.store_id
        AND m.user_id = auth.uid()
        AND m.role IN ('owner', 'admin', 'cashier')
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Não foi possível abrir esta mesa.';
  END IF;

  RETURN true;
END;
$function$;

-- A manually opened table is occupied before its first order. Allow orders to
-- join that still-open table session (and later orders to accumulate) instead
-- of requiring a second transition from available to occupied.
CREATE OR REPLACE FUNCTION public.validate_order_service_mode_and_reserve_table()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_table_number integer;
  v_table_status text;
  v_occupied_since timestamptz;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.stores
    WHERE id = NEW.store_id AND is_published = true
  ) THEN
    RAISE EXCEPTION 'Loja não encontrada ou cardápio não publicado.';
  END IF;

  IF NEW.fulfillment = 'delivery' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.stores
      WHERE id = NEW.store_id AND delivery_enabled = true
    ) THEN
      RAISE EXCEPTION 'Esta loja não recebe pedidos por delivery.';
    END IF;
    NEW.table_id := NULL;

  ELSIF NEW.fulfillment = 'pickup' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.stores
      WHERE id = NEW.store_id AND pickup_enabled = true
    ) THEN
      RAISE EXCEPTION 'Esta loja não oferece retirada.';
    END IF;
    NEW.table_id := NULL;

  ELSIF NEW.fulfillment = 'table' THEN
    IF NEW.table_number IS NULL
       OR coalesce(length(trim(NEW.table_number)), 0) = 0
       OR trim(NEW.table_number) ~ '[^0-9]' THEN
      RAISE EXCEPTION 'Número de mesa inválido.';
    END IF;

    v_table_number := trim(NEW.table_number)::integer;
    IF v_table_number < 1 OR v_table_number > 20 THEN
      RAISE EXCEPTION 'Mesa fora do limite cadastrado.';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM public.stores
      WHERE id = NEW.store_id AND table_service_enabled = true
    ) THEN
      RAISE EXCEPTION 'Esta loja não aceita pedidos por mesa.';
    END IF;

    SELECT t.id, t.status, t.occupied_since
    INTO NEW.table_id, v_table_status, v_occupied_since
    FROM public.store_tables t
    WHERE t.store_id = NEW.store_id
      AND t.table_number = v_table_number
      AND t.is_active = true
    FOR UPDATE;

    IF NEW.table_id IS NULL THEN
      RAISE EXCEPTION 'Essa mesa não está cadastrada ou ativa.';
    END IF;

    IF v_table_status = 'available' THEN
      UPDATE public.store_tables
      SET status = 'occupied'
      WHERE id = NEW.table_id
        AND status = 'available';
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Essa mesa acabou de ficar indisponível.';
      END IF;
    ELSIF v_table_status = 'occupied' AND v_occupied_since IS NOT NULL THEN
      -- Existing open session; accept the next order without reopening it.
      NULL;
    ELSE
      RAISE EXCEPTION 'Essa mesa não está em uma sessão aberta.';
    END IF;

  ELSE
    RAISE EXCEPTION 'Modo de atendimento inválido.';
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.open_store_table(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.open_store_table(uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.open_store_table(uuid) TO authenticated;
