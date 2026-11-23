-- Additive public projection required by invitation banners. It exposes only occupied slot keys,
-- never application, advertiser, location, contact, payment, or creative data.
CREATE OR REPLACE FUNCTION public.get_public_partner_ad_occupancy(p_store_slug text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
DECLARE
  v_store uuid;
  v_result jsonb;
BEGIN
  IF p_store_slug IS DISTINCT FROM 'tio-batata' OR NOT public.is_partner_module_enabled() THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT s.id INTO v_store
  FROM public.stores s
  WHERE s.slug = 'tio-batata' AND s.is_published IS TRUE
  LIMIT 1;

  IF v_store IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT coalesce(jsonb_agg(DISTINCT p.slot_key ORDER BY p.slot_key), '[]'::jsonb)
  INTO v_result
  FROM public.partner_ad_publications p
  JOIN public.partner_ad_slots s ON s.slot_key = p.slot_key
  WHERE s.store_id = v_store AND p.is_active IS TRUE;

  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_public_partner_ad_occupancy(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_partner_ad_occupancy(text) TO anon, authenticated;
