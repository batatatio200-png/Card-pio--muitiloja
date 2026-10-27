CREATE OR REPLACE FUNCTION public.get_public_order_status(p_token uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
SELECT jsonb_build_object(
  'order_number', o.order_number,
  'store_name', s.name,
  'store_slug', s.slug,
  'status', o.status,
  'fulfillment', o.fulfillment,
  'eta_minutes', o.eta_minutes,
  'created_at', o.created_at,
  'payment_method', o.payment_method,
  'payment_status', o.payment_status,
  'pix_qr_code', CASE WHEN o.payment_method = 'pix' AND o.payment_status = 'pending' THEN p.qr_code ELSE NULL END,
  'pix_qr_code_base64', CASE WHEN o.payment_method = 'pix' AND o.payment_status = 'pending' THEN p.qr_code_base64 ELSE NULL END,
  'pix_ticket_url', CASE WHEN o.payment_method = 'pix' AND o.payment_status = 'pending' THEN p.ticket_url ELSE NULL END,
  'pix_expires_at', CASE WHEN o.payment_method = 'pix' AND o.payment_status = 'pending' THEN p.expires_at ELSE NULL END,
  'thank_video_url', (
    SELECT sc.video_url FROM public.storefront_cards sc
    WHERE sc.store_id=o.store_id AND sc.kind='announcement' AND sc.is_active AND sc.video_url IS NOT NULL
    ORDER BY sc.sort_order, sc.created_at LIMIT 1
  ),
  'partners', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'title', sc.title,
      'description', sc.description,
      'image_path', sc.image_path,
      'link_url', sc.link_url,
      'sort_order', sc.sort_order
    ) ORDER BY sc.sort_order, sc.created_at)
    FROM public.storefront_cards sc
    WHERE sc.store_id=o.store_id AND sc.kind='partnership' AND sc.is_active
  ), '[]'::jsonb)
)
FROM public.orders o
JOIN public.stores s ON s.id=o.store_id
LEFT JOIN public.order_pix_payments p ON p.order_id=o.id
WHERE o.tracking_token=p_token;
$function$;
