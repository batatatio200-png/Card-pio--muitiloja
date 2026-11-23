-- Additive QR-origin address metadata. No coordinates or existing rows are changed.
DO $preflight$
BEGIN
  IF to_regclass('public.store_qr_origins') IS NULL
     OR to_regprocedure('public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,boolean)') IS NULL
     OR to_regprocedure('public.get_store_qr_origins_for_owner(uuid)') IS NULL THEN
    RAISE EXCEPTION '082 requires the deployed store QR-origin schema and owner RPCs';
  END IF;
END
$preflight$;

ALTER TABLE public.store_qr_origins
  ADD COLUMN IF NOT EXISTS address jsonb NOT NULL DEFAULT '{}'::jsonb;
DO $constraint$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'store_qr_origins_address_object') THEN
    ALTER TABLE public.store_qr_origins
      ADD CONSTRAINT store_qr_origins_address_object CHECK (jsonb_typeof(address) = 'object');
  END IF;
END
$constraint$;

-- Replace the prior RPC signature with a version that accepts optional address metadata.
DROP FUNCTION public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,boolean);
CREATE FUNCTION public.save_store_qr_origin(
  p_store_id uuid, p_origin_key text, p_label text,
  p_latitude numeric, p_longitude numeric,
  p_city text, p_neighborhood text,
  p_address jsonb, p_is_active boolean DEFAULT true
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_id uuid;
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
     OR (p_neighborhood IS NOT NULL AND length(trim(p_neighborhood)) > 100)
     OR p_address IS NULL OR jsonb_typeof(p_address) <> 'object' THEN
    RAISE EXCEPTION 'Invalid address metadata';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_each_text(p_address) AS e(key,value)
    WHERE key NOT IN ('street','number','state','postcode','country') OR length(value) > 180
  ) THEN RAISE EXCEPTION 'Invalid address field'; END IF;
  IF NOT public.is_store_admin(p_store_id) THEN
    RAISE EXCEPTION 'Only a store owner/admin can edit this store QR location';
  END IF;
  INSERT INTO public.store_qr_origins(
    store_id,origin_key,label,latitude,longitude,city,neighborhood,address,is_active,updated_at
  ) VALUES (
    p_store_id,lower(trim(p_origin_key)),trim(p_label),p_latitude,p_longitude,
    nullif(trim(p_city),''),nullif(trim(p_neighborhood),''),p_address,coalesce(p_is_active,true),now()
  ) ON CONFLICT (store_id,origin_key) DO UPDATE SET
    label=EXCLUDED.label, latitude=EXCLUDED.latitude, longitude=EXCLUDED.longitude,
    city=EXCLUDED.city, neighborhood=EXCLUDED.neighborhood, address=EXCLUDED.address,
    is_active=EXCLUDED.is_active, updated_at=now()
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,jsonb,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,jsonb,boolean) TO authenticated,service_role;

DROP FUNCTION public.get_store_qr_origins_for_owner(uuid);
CREATE FUNCTION public.get_store_qr_origins_for_owner(p_store_id uuid)
RETURNS TABLE(origin_key text,label text,latitude numeric,longitude numeric,city text,neighborhood text,address jsonb,is_active boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN
    RAISE EXCEPTION 'Only a store owner/admin can read this store QR location';
  END IF;
  RETURN QUERY SELECT q.origin_key,q.label,q.latitude,q.longitude,q.city,q.neighborhood,q.address,q.is_active
    FROM public.store_qr_origins q WHERE q.store_id=p_store_id ORDER BY q.origin_key;
END;
$function$;
REVOKE ALL ON FUNCTION public.get_store_qr_origins_for_owner(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_store_qr_origins_for_owner(uuid) TO authenticated,service_role;
