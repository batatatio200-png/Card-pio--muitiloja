ALTER TABLE public.store_tv_settings ADD COLUMN IF NOT EXISTS store_cep text;
ALTER TABLE public.store_tv_settings ADD COLUMN IF NOT EXISTS store_address text;
ALTER TABLE public.store_tv_settings ADD COLUMN IF NOT EXISTS store_number text;
ALTER TABLE public.store_tv_settings ADD COLUMN IF NOT EXISTS store_complement text;
ALTER TABLE public.store_tv_settings ADD COLUMN IF NOT EXISTS store_neighborhood text;
ALTER TABLE public.store_tv_settings ADD COLUMN IF NOT EXISTS store_city text;
ALTER TABLE public.store_tv_settings ADD COLUMN IF NOT EXISTS store_state text;
ALTER TABLE public.store_tv_settings ADD COLUMN IF NOT EXISTS latitude double precision;
ALTER TABLE public.store_tv_settings ADD COLUMN IF NOT EXISTS longitude double precision;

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
  JOIN public.stores s ON s.id=o.store_id
  JOIN public.store_tv_settings t ON t.store_id=o.store_id
  WHERE s.slug=p_store_slug
    AND s.is_published=true
    AND t.show_order_notifications=true
    AND o.status IN ('new','ready')
    AND o.updated_at > now() - interval '10 minutes'
  ORDER BY o.updated_at DESC
  LIMIT 10
) q;
$function$;
REVOKE ALL ON FUNCTION public.get_tv_order_notifications(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_tv_order_notifications(text) TO anon, authenticated;
