CREATE OR REPLACE FUNCTION public.get_tv_order_queue(p_store_slug text)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'order_number', q.order_number,
        'status', q.status,
        'first_name', q.first_name,
        'updated_at', q.updated_at
      ) ORDER BY (q.status = 'ready') DESC, q.updated_at
    ),
    '[]'::jsonb
  )
  FROM (
    SELECT
      o.order_number,
      o.status,
      CASE
        WHEN o.status = 'ready' THEN NULLIF(left(regexp_replace(split_part(btrim(coalesce(o.customer_name, '')), ' ', 1), '[^[:alpha:]À-ÿ-]', '', 'g'), 30), '')
        ELSE NULL
      END AS first_name,
      o.updated_at
    FROM public.orders AS o
    JOIN public.stores AS s ON s.id = o.store_id
    JOIN public.store_tv_settings AS t ON t.store_id = o.store_id
    WHERE s.slug = p_store_slug
      AND s.is_published = true
      AND t.show_order_notifications = true
      AND o.status IN ('confirmed', 'preparing', 'ready')
      AND o.created_at > now() - interval '4 hours'
      AND (o.status <> 'ready' OR o.updated_at > now() - interval '10 minutes')
    ORDER BY o.updated_at DESC
    LIMIT 8
  ) AS q;
$function$;

REVOKE ALL ON FUNCTION public.get_tv_order_queue(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_tv_order_queue(text) TO anon, authenticated;
