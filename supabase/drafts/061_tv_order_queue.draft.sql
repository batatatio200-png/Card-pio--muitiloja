ALTER TABLE public.store_tv_settings
  ADD COLUMN IF NOT EXISTS show_order_queue boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS show_ready_customer_first_name boolean NOT NULL DEFAULT false;

ALTER TABLE public.store_tv_settings
  ADD COLUMN IF NOT EXISTS show_order_queue boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS show_ready_customer_first_name boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.get_tv_order_queue(
  p_terminal_id uuid,
  p_include_first_name boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_store_id uuid;
  v_include_first_name boolean;
  v_rows jsonb;
BEGIN
  SELECT tv.store_id, t.show_ready_customer_first_name
    INTO v_store_id, v_include_first_name
  FROM public.store_tv_terminals AS tv
  JOIN public.stores AS s ON s.id = tv.store_id
  JOIN public.store_tv_licenses AS l
    ON l.id = tv.license_id AND l.store_id = tv.store_id
  JOIN public.store_tv_settings AS t ON t.store_id = tv.store_id
  WHERE tv.id = p_terminal_id
    AND tv.store_id IS NOT NULL
    AND tv.is_active = true
    AND tv.paired_at IS NOT NULL
    AND s.is_published = true
    AND s.approval_status = 'approved'
    AND l.status = 'active'
    AND t.show_order_queue = true;

  IF v_store_id IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'order_number', q.order_number,
      'status', q.status,
      'first_name', q.first_name,
      'updated_at', q.updated_at
    ) ORDER BY (q.status = 'ready') DESC, q.updated_at
  ), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      o.order_number,
      o.status,
      CASE
        WHEN o.status = 'ready'
          AND p_include_first_name
          AND v_include_first_name
        THEN NULLIF(left(regexp_replace(
          split_part(btrim(coalesce(o.customer_name, '')), ' ', 1),
          '[^[:alpha:]À-ÿ-]', '', 'g'), 30), '')
        ELSE NULL
      END AS first_name,
      o.updated_at
    FROM public.orders AS o
    WHERE o.store_id = v_store_id
      AND o.status IN ('confirmed', 'preparing', 'ready')
    ORDER BY (o.status = 'ready') DESC, o.updated_at
    LIMIT 20
  ) AS q;

  RETURN COALESCE(v_rows, '[]'::jsonb);
END;
$function$;

REVOKE ALL ON FUNCTION public.get_tv_order_queue(uuid, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_tv_order_queue(uuid, boolean)
  TO anon, authenticated;
