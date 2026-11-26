-- Optional TV catalog fields and order-status notifications shown between playlist slides.
ALTER TABLE public.store_tv_settings
  ADD COLUMN IF NOT EXISTS show_product_descriptions boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS show_product_prices boolean NOT NULL DEFAULT true;

CREATE OR REPLACE FUNCTION public.get_tv_order_notifications(p_store_slug text)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
SELECT COALESCE(jsonb_agg(jsonb_build_object(
  'order_number', q.order_number,
  'status', q.status,
  'updated_at', q.updated_at
) ORDER BY q.updated_at DESC), '[]'::jsonb)
FROM (
  SELECT o.order_number, o.status, o.updated_at
  FROM public.orders o
  JOIN public.stores s ON s.id = o.store_id
  JOIN public.store_tv_settings t ON t.store_id = o.store_id
  WHERE s.slug = p_store_slug
    AND s.is_published = true
    AND t.show_order_notifications = true
    AND o.status IN ('new','confirmed','preparing','ready','out_for_delivery','delivered','cancelled')
    AND o.updated_at > now() - interval '10 minutes'
  ORDER BY o.updated_at DESC
  LIMIT 10
) q;
$function$;

REVOKE ALL ON FUNCTION public.get_tv_order_notifications(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_tv_order_notifications(text) TO anon, authenticated;
