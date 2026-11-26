-- TV order status changes: include waiter orders from creation and show final transitions briefly.
CREATE OR REPLACE FUNCTION public.get_tv_order_notifications(p_store_slug text)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
SELECT COALESCE(jsonb_agg(
  jsonb_build_object(
    'order_number', q.order_number,
    'status', q.status,
    'updated_at', q.updated_at,
    'first_name', q.first_name,
    'table_number', q.table_number,
    'waiter_name', q.waiter_name,
    'items', q.items
  ) ORDER BY q.updated_at DESC
), '[]'::jsonb)
FROM (
  SELECT
    o.order_number,
    o.status,
    o.updated_at,
    NULLIF(split_part(trim(coalesce(o.customer_name, '')), ' ', 1), '') AS first_name,
    COALESCE(NULLIF(trim(o.table_number), ''), t.table_number::text) AS table_number,
    COALESCE(NULLIF(trim(o.assigned_waiter_name), ''), NULLIF(trim(o.created_by_display_name), '')) AS waiter_name,
    (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'name', i.product_name_snapshot,
        'quantity', i.quantity,
        'quantity_unit', COALESCE(to_jsonb(i)->>'quantity_unit', 'unit')
      ) ORDER BY i.id), '[]'::jsonb)
      FROM public.order_items i
      WHERE i.store_id = o.store_id
        AND i.order_id = o.id
        AND COALESCE(i.service_status, 'pending') <> 'delivered'
    ) AS items
  FROM public.orders o
  JOIN public.stores s ON s.id = o.store_id
  JOIN public.store_tv_settings tv ON tv.store_id = o.store_id
  LEFT JOIN public.store_tables t ON t.id = o.table_id AND t.store_id = o.store_id
  WHERE s.slug = p_store_slug
    AND s.is_published = true
    AND tv.show_order_notifications = true
    AND (
      o.status IN ('new', 'confirmed', 'preparing', 'ready', 'out_for_delivery')
      OR (o.status IN ('delivered', 'cancelled') AND o.updated_at >= now() - interval '90 seconds')
    )
  ORDER BY o.updated_at DESC
  LIMIT 12
) q;
$function$;

REVOKE ALL ON FUNCTION public.get_tv_order_notifications(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_tv_order_notifications(text) TO anon, authenticated;
