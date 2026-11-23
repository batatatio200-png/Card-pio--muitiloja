-- 081 forward migration: replace the older partner-only QR-origin RPC gate.
-- The store_locations/store_qr_origins schema and functions were already deployed by 077.
-- This migration changes only these two function definitions and grants; it changes no rows.
DO $preflight$
BEGIN
  IF to_regclass('public.stores') IS NULL
     OR to_regclass('public.store_members') IS NULL
     OR to_regclass('public.store_qr_origins') IS NULL
     OR to_regprocedure('public.is_store_admin(uuid)') IS NULL THEN
    RAISE EXCEPTION '081 requires stores, store_members, store_qr_origins and is_store_admin(uuid)';
  END IF;
  IF to_regprocedure('public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,boolean)') IS NULL
     OR to_regprocedure('public.get_store_qr_origins_for_owner(uuid)') IS NULL THEN
    RAISE EXCEPTION '081 requires the existing QR-origin RPC signatures';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION public.save_store_qr_origin(
  p_store_id uuid,
  p_origin_key text,
  p_label text,
  p_latitude numeric,
  p_longitude numeric,
  p_city text,
  p_neighborhood text,
  p_is_active boolean DEFAULT true
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF p_origin_key IS NULL OR lower(trim(p_origin_key)) !~ '^[a-z0-9][a-z0-9-]{0,49}$'
     OR p_label IS NULL OR length(trim(p_label)) NOT BETWEEN 1 AND 80 THEN
    RAISE EXCEPTION 'Invalid QR origin key or label';
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL)
     OR (p_latitude IS NOT NULL AND p_latitude NOT BETWEEN -90 AND 90)
     OR (p_longitude IS NOT NULL AND p_longitude NOT BETWEEN -180 AND 180) THEN
    RAISE EXCEPTION 'Invalid coordinate pair';
  END IF;
  IF (p_city IS NOT NULL AND length(trim(p_city)) NOT BETWEEN 1 AND 100)
     OR (p_neighborhood IS NOT NULL AND length(trim(p_neighborhood)) > 100) THEN
    RAISE EXCEPTION 'Invalid locality';
  END IF;
  IF NOT public.is_store_admin(p_store_id) THEN
    RAISE EXCEPTION 'Only a store owner/admin can edit this store QR location';
  END IF;

  INSERT INTO public.store_qr_origins(
    store_id, origin_key, label, latitude, longitude, city, neighborhood, is_active, updated_at
  ) VALUES (
    p_store_id, lower(trim(p_origin_key)), trim(p_label), p_latitude, p_longitude,
    nullif(trim(p_city), ''), nullif(trim(p_neighborhood), ''), coalesce(p_is_active, true), now()
  )
  ON CONFLICT (store_id, origin_key) DO UPDATE SET
    label = EXCLUDED.label,
    latitude = EXCLUDED.latitude,
    longitude = EXCLUDED.longitude,
    city = EXCLUDED.city,
    neighborhood = EXCLUDED.neighborhood,
    is_active = EXCLUDED.is_active,
    updated_at = now()
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,boolean) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_store_qr_origins_for_owner(p_store_id uuid)
RETURNS TABLE(
  origin_key text,
  label text,
  latitude numeric,
  longitude numeric,
  city text,
  neighborhood text,
  is_active boolean
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN
    RAISE EXCEPTION 'Only a store owner/admin can read this store QR location';
  END IF;
  RETURN QUERY
  SELECT q.origin_key, q.label, q.latitude, q.longitude, q.city, q.neighborhood, q.is_active
  FROM public.store_qr_origins q
  WHERE q.store_id = p_store_id
  ORDER BY q.origin_key;
END;
$function$;
REVOKE ALL ON FUNCTION public.get_store_qr_origins_for_owner(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_store_qr_origins_for_owner(uuid) TO authenticated, service_role;
