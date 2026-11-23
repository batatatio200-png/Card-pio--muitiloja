-- 077 draft: persistent QR-origin pins and secure nearby-partner read API.
-- Apply only to the isolated test project until reviewed against every target schema.
-- This is not production-ready and does not use visitor GPS.

DO $preflight$
DECLARE
  v_missing text[];
BEGIN
  IF to_regclass('public.stores') IS NULL OR to_regclass('public.partner_profiles') IS NULL THEN
    RAISE EXCEPTION '077 requires public.stores and the canonical partner_profiles table';
  END IF;
  IF to_regclass('public.store_locations') IS NOT NULL
     OR to_regclass('public.store_qr_origins') IS NOT NULL
     OR to_regclass('public.external_partner_profiles') IS NOT NULL THEN
    RAISE EXCEPTION 'A 077 table already exists; reconcile its schema instead of masking drift';
  END IF;
  SELECT array_agg(expected.column_name || ':' || expected.udt_name ORDER BY expected.column_name)
    INTO v_missing
  FROM (VALUES
    ('id','uuid'),('name','text'),('slug','text'),('is_published','bool'),
    ('approval_status','text'),('owner_user_id','uuid')
  ) AS expected(column_name,udt_name)
  WHERE NOT EXISTS (
    SELECT 1 FROM information_schema.columns c
    WHERE c.table_schema='public' AND c.table_name='stores'
      AND c.column_name=expected.column_name AND c.udt_name=expected.udt_name
  );
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'Store publication/ownership contract is missing or drifted: %', array_to_string(v_missing, ', ');
  END IF;
  SELECT array_agg(expected.column_name || ':' || expected.udt_name ORDER BY expected.column_name)
    INTO v_missing
  FROM (VALUES
    ('store_id','uuid'),('title','text'),('description','text'),('category','text'),
    ('city','text'),('neighborhood','text'),('cover_url','text'),('is_active','bool'),
    ('min_price','numeric'),('max_price','numeric'),('capacity','int4'),
    ('entry_contexts','_text'),('welcome_featured','bool'),
    ('welcome_feature_priority','int4'),('welcome_feature_note','text')
  ) AS expected(column_name,udt_name)
  WHERE NOT EXISTS (
    SELECT 1 FROM information_schema.columns c
    WHERE c.table_schema='public' AND c.table_name='partner_profiles'
      AND c.column_name=expected.column_name AND c.udt_name=expected.udt_name
  );
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '061/062 partner_profiles contract is missing or drifted: %', array_to_string(v_missing, ', ');
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='partner_profiles' AND column_name='approval_status'
  ) THEN
    RAISE EXCEPTION 'partner_profiles.approval_status already exists; reconcile before applying 077';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.partner_profiles'::regclass
      AND conname='partner_profiles_location_approval_status_check'
  ) OR to_regclass('public.partner_profiles_location_public_idx') IS NOT NULL THEN
    RAISE EXCEPTION 'A named 077 partner-profile object already exists; reconcile before applying';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='public.partner_profiles'::regclass AND NOT tgisinternal
      AND tgname='partner_profile_approval_guard'
  ) OR EXISTS (
    SELECT 1 FROM pg_policy
    WHERE polrelid=to_regclass('public.external_partner_profiles')
      AND polname='external_partner_profiles_owner_read'
  ) THEN
    RAISE EXCEPTION 'A named 077 trigger or policy already exists; reconcile before applying';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = ANY(ARRAY[
      'guard_partner_profile_approval','set_store_location','get_store_location_for_owner',
      'save_store_qr_origin','get_store_qr_origins_for_owner','create_external_partner_profile',
      'update_external_partner_profile','set_external_partner_active',
      'review_external_partner_profile','review_store_partner_profile','get_qr_nearby_partners'
    ])
  ) THEN
    RAISE EXCEPTION 'A 077 RPC already exists; reconcile function drift before applying';
  END IF;
  IF to_regprocedure('public.get_public_partner_guide(text,text,integer,numeric)') IS NULL
     OR to_regprocedure('public.get_public_partner_guide(text,text,integer,numeric,text)') IS NULL
     OR to_regprocedure('public.get_featured_partner_for_entry(text)') IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM pg_proc p WHERE p.oid='public.get_public_partner_guide(text,text,integer,numeric)'::regprocedure
         AND p.pronargdefaults=4
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_proc p WHERE p.oid='public.get_public_partner_guide(text,text,integer,numeric,text)'::regprocedure
         AND p.pronargdefaults=0
     ) THEN
    RAISE EXCEPTION '077 requires the unambiguous 061/062 partner RPC signatures';
  END IF;
  IF has_table_privilege('anon','public.partner_profiles','SELECT')
     OR NOT has_function_privilege('anon','public.get_public_partner_guide(text,text,integer,numeric,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Public partner access must be through the restricted RPC, never direct table SELECT';
  END IF;
END
$preflight$;

-- Private saved store location. Do not add these coordinates to the broadly readable stores row.
CREATE TABLE public.store_locations (
  store_id uuid PRIMARY KEY REFERENCES public.stores(id) ON DELETE CASCADE,
  latitude numeric(9,6),
  longitude numeric(9,6),
  city text,
  neighborhood text,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT store_locations_coordinate_pair CHECK (
    (latitude IS NULL) = (longitude IS NULL)
    AND (latitude IS NULL OR latitude BETWEEN -90 AND 90)
    AND (longitude IS NULL OR longitude BETWEEN -180 AND 180)
  ),
  CONSTRAINT store_locations_locality_length CHECK (
    (city IS NULL OR length(trim(city)) BETWEEN 1 AND 100)
    AND (neighborhood IS NULL OR length(trim(neighborhood)) <= 100)
  )
);
ALTER TABLE public.store_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_locations FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_locations FROM PUBLIC, anon, authenticated;

-- Optional named QR pin; the QR carries only the opaque origin_key, never coordinates.
CREATE TABLE public.store_qr_origins (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  origin_key text NOT NULL CHECK (origin_key ~ '^[a-z0-9][a-z0-9-]{0,49}$'),
  label text NOT NULL CHECK (length(trim(label)) BETWEEN 1 AND 80),
  latitude numeric(9,6),
  longitude numeric(9,6),
  city text,
  neighborhood text,
  is_active boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT store_qr_origins_coordinate_pair CHECK (
    (latitude IS NULL) = (longitude IS NULL)
    AND (latitude IS NULL OR latitude BETWEEN -90 AND 90)
    AND (longitude IS NULL OR longitude BETWEEN -180 AND 180)
  ),
  CONSTRAINT store_qr_origins_locality_length CHECK (
    (city IS NULL OR length(trim(city)) BETWEEN 1 AND 100)
    AND (neighborhood IS NULL OR length(trim(neighborhood)) <= 100)
  ),
  CONSTRAINT store_qr_origins_store_key UNIQUE (store_id, origin_key)
);
CREATE INDEX store_qr_origins_active_lookup_idx
  ON public.store_qr_origins (store_id, origin_key) WHERE is_active;
ALTER TABLE public.store_qr_origins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_qr_origins FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_qr_origins FROM PUBLIC, anon, authenticated;

-- Existing partner_profiles are store-linked entries. Approval is explicit and defaults closed.
ALTER TABLE public.partner_profiles
  ADD COLUMN approval_status text NOT NULL DEFAULT 'pending';
ALTER TABLE public.partner_profiles
  ADD CONSTRAINT partner_profiles_location_approval_status_check
  CHECK (approval_status IN ('pending','approved','rejected'));
CREATE INDEX partner_profiles_location_public_idx
  ON public.partner_profiles (store_id, is_active)
  WHERE approval_status = 'approved';
REVOKE ALL ON public.partner_profiles FROM PUBLIC, anon;
DO $revoke_partner_columns$
DECLARE v_column text;
BEGIN
  FOR v_column IN
    SELECT a.attname FROM pg_attribute a
    WHERE a.attrelid = 'public.partner_profiles'::regclass
      AND a.attnum > 0 AND NOT a.attisdropped
  LOOP
    EXECUTE format('REVOKE ALL PRIVILEGES (%I) ON TABLE public.partner_profiles FROM PUBLIC, anon', v_column);
  END LOOP;
END
$revoke_partner_columns$;

CREATE FUNCTION public.guard_partner_profile_approval()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.approval_status <> 'pending' AND NOT public.is_platform_admin() THEN
      RAISE EXCEPTION 'Only the platform owner can approve a partner profile';
    END IF;
  ELSIF NEW.approval_status IS DISTINCT FROM OLD.approval_status
        AND NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Only the platform owner can change partner approval';
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER partner_profile_approval_guard
BEFORE INSERT OR UPDATE OF approval_status ON public.partner_profiles
FOR EACH ROW EXECUTE FUNCTION public.guard_partner_profile_approval();
REVOKE ALL ON FUNCTION public.guard_partner_profile_approval() FROM PUBLIC, anon, authenticated;

-- Separate profile for a partner without a hosted catalog. Its owner has no store/order access.
CREATE TABLE public.external_partner_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 100),
  description text NOT NULL DEFAULT '' CHECK (length(description) <= 1000),
  category text NOT NULL CHECK (category IN ('hospedagem','camping','barraca','beleza','lazer','mesa','outro')),
  city text NOT NULL CHECK (length(trim(city)) BETWEEN 1 AND 100),
  neighborhood text NOT NULL DEFAULT '' CHECK (length(neighborhood) <= 100),
  latitude numeric(9,6) NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude numeric(9,6) NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  cover_url text CHECK (cover_url IS NULL OR cover_url ~ '^https://'),
  promo_text text NOT NULL DEFAULT '' CHECK (length(promo_text) <= 240),
  destination_url text CHECK (destination_url IS NULL OR destination_url ~ '^https://'),
  is_active boolean NOT NULL DEFAULT false,
  approval_status text NOT NULL DEFAULT 'pending'
    CHECK (approval_status IN ('pending','approved','rejected')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX external_partner_profiles_owner_user_id_idx
  ON public.external_partner_profiles (owner_user_id);
CREATE INDEX external_partner_profiles_public_idx
  ON public.external_partner_profiles (is_active, approval_status, city, neighborhood);
ALTER TABLE public.external_partner_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.external_partner_profiles FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.external_partner_profiles FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE ON public.external_partner_profiles FROM authenticated;
GRANT SELECT ON public.external_partner_profiles TO authenticated;
CREATE POLICY external_partner_profiles_owner_read
ON public.external_partner_profiles FOR SELECT TO authenticated
USING (owner_user_id = auth.uid() OR public.is_platform_admin());

CREATE FUNCTION public.set_store_location(
  p_store_id uuid,
  p_latitude numeric,
  p_longitude numeric,
  p_city text,
  p_neighborhood text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_owner uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL)
     OR (p_latitude IS NOT NULL AND p_latitude NOT BETWEEN -90 AND 90)
     OR (p_longitude IS NOT NULL AND p_longitude NOT BETWEEN -180 AND 180) THEN
    RAISE EXCEPTION 'Invalid coordinate pair';
  END IF;
  IF (p_city IS NOT NULL AND length(trim(p_city)) NOT BETWEEN 1 AND 100)
     OR (p_neighborhood IS NOT NULL AND length(trim(p_neighborhood)) > 100) THEN
    RAISE EXCEPTION 'Invalid locality';
  END IF;
  SELECT s.owner_user_id INTO v_owner FROM public.stores s WHERE s.id = p_store_id;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'Store not found'; END IF;
  IF NOT public.is_store_admin(p_store_id) AND NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Only a store owner/admin or platform owner can edit this location';
  END IF;
  INSERT INTO public.store_locations(store_id, latitude, longitude, city, neighborhood, updated_at)
  VALUES (p_store_id, p_latitude, p_longitude, nullif(trim(p_city), ''), nullif(trim(p_neighborhood), ''), now())
  ON CONFLICT (store_id) DO UPDATE SET
    latitude = EXCLUDED.latitude,
    longitude = EXCLUDED.longitude,
    city = EXCLUDED.city,
    neighborhood = EXCLUDED.neighborhood,
    updated_at = now();
END;
$function$;
REVOKE ALL ON FUNCTION public.set_store_location(uuid,numeric,numeric,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_store_location(uuid,numeric,numeric,text,text) TO authenticated;

CREATE FUNCTION public.get_store_location_for_owner(p_store_id uuid)
RETURNS TABLE(latitude numeric, longitude numeric, city text, neighborhood text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_owner uuid;
BEGIN
  SELECT s.owner_user_id INTO v_owner FROM public.stores s WHERE s.id = p_store_id;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'Store not found'; END IF;
  IF auth.uid() IS NULL OR (NOT public.is_store_admin(p_store_id) AND NOT public.is_platform_admin()) THEN
    RAISE EXCEPTION 'Only a store owner/admin or platform owner can read this location';
  END IF;
  RETURN QUERY SELECT l.latitude,l.longitude,l.city,l.neighborhood
  FROM public.store_locations l WHERE l.store_id = p_store_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.get_store_location_for_owner(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_store_location_for_owner(uuid) TO authenticated;

CREATE FUNCTION public.save_store_qr_origin(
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
  v_owner uuid;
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
  SELECT s.owner_user_id INTO v_owner FROM public.stores s WHERE s.id = p_store_id;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'Store not found'; END IF;
  IF NOT public.is_store_admin(p_store_id) AND NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Only a store owner/admin or platform owner can edit this QR location';
  END IF;
  INSERT INTO public.store_qr_origins(store_id, origin_key, label, latitude, longitude, city, neighborhood, is_active, updated_at)
  VALUES (p_store_id, lower(trim(p_origin_key)), trim(p_label), p_latitude, p_longitude,
          nullif(trim(p_city), ''), nullif(trim(p_neighborhood), ''), coalesce(p_is_active, true), now())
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
GRANT EXECUTE ON FUNCTION public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,boolean) TO authenticated;

CREATE FUNCTION public.get_store_qr_origins_for_owner(p_store_id uuid)
RETURNS TABLE(origin_key text, label text, latitude numeric, longitude numeric,
              city text, neighborhood text, is_active boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_owner uuid;
BEGIN
  SELECT s.owner_user_id INTO v_owner FROM public.stores s WHERE s.id = p_store_id;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'Store not found'; END IF;
  IF auth.uid() IS NULL OR (NOT public.is_store_admin(p_store_id) AND NOT public.is_platform_admin()) THEN
    RAISE EXCEPTION 'Only a store owner/admin or platform owner can read QR pins';
  END IF;
  RETURN QUERY SELECT q.origin_key,q.label,q.latitude,q.longitude,q.city,q.neighborhood,q.is_active
  FROM public.store_qr_origins q WHERE q.store_id = p_store_id ORDER BY q.origin_key;
END;
$function$;
REVOKE ALL ON FUNCTION public.get_store_qr_origins_for_owner(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_store_qr_origins_for_owner(uuid) TO authenticated;

CREATE FUNCTION public.create_external_partner_profile(
  p_title text,
  p_description text,
  p_category text,
  p_city text,
  p_neighborhood text,
  p_latitude numeric,
  p_longitude numeric,
  p_cover_url text,
  p_promo_text text,
  p_destination_url text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF p_latitude IS NULL OR p_longitude IS NULL
     OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'A valid independent partner location is required';
  END IF;
  INSERT INTO public.external_partner_profiles(
    owner_user_id, title, description, category, city, neighborhood,
    latitude, longitude, cover_url, promo_text, destination_url,
    is_active, approval_status, updated_at
  ) VALUES (
    auth.uid(), trim(p_title), coalesce(p_description,''), p_category, trim(p_city), coalesce(p_neighborhood,''),
    p_latitude, p_longitude, nullif(trim(p_cover_url),''), coalesce(p_promo_text,''), nullif(trim(p_destination_url),''),
    false, 'pending', now()
  ) RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.create_external_partner_profile(text,text,text,text,text,numeric,numeric,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_external_partner_profile(text,text,text,text,text,numeric,numeric,text,text,text) TO authenticated;

CREATE FUNCTION public.update_external_partner_profile(
  p_profile_id uuid,
  p_title text,
  p_description text,
  p_category text,
  p_city text,
  p_neighborhood text,
  p_latitude numeric,
  p_longitude numeric,
  p_cover_url text,
  p_promo_text text,
  p_destination_url text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_owner uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF p_latitude IS NULL OR p_longitude IS NULL
     OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'A valid independent partner location is required';
  END IF;
  SELECT owner_user_id INTO v_owner FROM public.external_partner_profiles WHERE id = p_profile_id FOR UPDATE;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'Partner profile not found'; END IF;
  IF v_owner <> auth.uid() AND NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Only this external partner or the platform owner can edit it';
  END IF;
  UPDATE public.external_partner_profiles SET
    title = trim(p_title), description = coalesce(p_description,''), category = p_category,
    city = trim(p_city), neighborhood = coalesce(p_neighborhood,''),
    latitude = p_latitude, longitude = p_longitude,
    cover_url = nullif(trim(p_cover_url),''), promo_text = coalesce(p_promo_text,''),
    destination_url = nullif(trim(p_destination_url),''),
    approval_status = 'pending', is_active = false, updated_at = now()
  WHERE id = p_profile_id;
  RETURN 'pending_review';
END;
$function$;
REVOKE ALL ON FUNCTION public.update_external_partner_profile(uuid,text,text,text,text,text,numeric,numeric,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_external_partner_profile(uuid,text,text,text,text,text,numeric,numeric,text,text,text) TO authenticated;

CREATE FUNCTION public.set_external_partner_active(p_profile_id uuid, p_is_active boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_owner uuid; v_status text;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  SELECT owner_user_id, approval_status INTO v_owner, v_status
  FROM public.external_partner_profiles WHERE id = p_profile_id FOR UPDATE;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'Partner profile not found'; END IF;
  IF v_owner <> auth.uid() AND NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Only this external partner or the platform owner can change its active state';
  END IF;
  IF coalesce(p_is_active, false) AND v_status <> 'approved' THEN
    RAISE EXCEPTION 'Partner profile must be approved before activation';
  END IF;
  UPDATE public.external_partner_profiles SET is_active = coalesce(p_is_active, false), updated_at = now()
  WHERE id = p_profile_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.set_external_partner_active(uuid,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_external_partner_active(uuid,boolean) TO authenticated;

CREATE FUNCTION public.review_external_partner_profile(p_profile_id uuid, p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can review partners'; END IF;
  IF p_status NOT IN ('pending','approved','rejected') THEN RAISE EXCEPTION 'Invalid approval status'; END IF;
  UPDATE public.external_partner_profiles
  SET approval_status = p_status,
      is_active = CASE WHEN p_status = 'approved' THEN is_active ELSE false END,
      updated_at = now()
  WHERE id = p_profile_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Partner profile not found'; END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public.review_external_partner_profile(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_external_partner_profile(uuid,text) TO authenticated;

CREATE FUNCTION public.review_store_partner_profile(p_profile_id uuid, p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can review partners'; END IF;
  IF p_status NOT IN ('pending','approved','rejected') THEN RAISE EXCEPTION 'Invalid approval status'; END IF;
  UPDATE public.partner_profiles SET approval_status = p_status WHERE id = p_profile_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Partner profile not found'; END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public.review_store_partner_profile(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_store_partner_profile(uuid,text) TO authenticated;

-- Tighten the already-audited partner-guide endpoints too: a new profile is pending,
-- and hosted catalog links are derived from the linked, published store slug. The five-argument
-- context overload has no defaults so it cannot be ambiguous with the legacy four-argument RPC.
CREATE OR REPLACE FUNCTION public.get_public_partner_guide(
  p_place text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_group_size integer DEFAULT NULL::integer,
  p_max_price numeric DEFAULT NULL::numeric
)
RETURNS TABLE(title text, category text, description text, city text, neighborhood text,
              min_price numeric, max_price numeric, capacity integer, cover_url text,
              catalog_url text, store_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  SELECT pp.title, pp.category, pp.description, pp.city, pp.neighborhood,
         pp.min_price, pp.max_price, pp.capacity, pp.cover_url,
         '/web.html?loja=' || s.slug, s.name
  FROM public.partner_profiles pp
  JOIN public.stores s ON s.id = pp.store_id
  WHERE pp.is_active IS TRUE AND pp.approval_status = 'approved'
    AND s.is_published IS TRUE AND s.approval_status = 'approved'
    AND (nullif(btrim(p_place), '') IS NULL OR pp.city ILIKE '%' || btrim(p_place) || '%'
         OR pp.neighborhood ILIKE '%' || btrim(p_place) || '%')
    AND (nullif(btrim(p_category), '') IS NULL OR pp.category = btrim(p_category))
    AND (p_group_size IS NULL OR pp.capacity IS NOT NULL AND pp.capacity >= p_group_size)
    AND (p_max_price IS NULL OR pp.min_price IS NOT NULL AND pp.min_price <= p_max_price)
  ORDER BY pp.city, pp.neighborhood, pp.category, pp.title;
$function$;
CREATE OR REPLACE FUNCTION public.get_public_partner_guide(
  p_place text,
  p_category text,
  p_group_size integer,
  p_max_price numeric,
  p_context text
)
RETURNS TABLE(title text, category text, description text, city text, neighborhood text,
              min_price numeric, max_price numeric, capacity integer, cover_url text,
              catalog_url text, store_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  SELECT pp.title, pp.category, pp.description, pp.city, pp.neighborhood,
         pp.min_price, pp.max_price, pp.capacity, pp.cover_url,
         '/web.html?loja=' || s.slug, s.name
  FROM public.partner_profiles pp
  JOIN public.stores s ON s.id = pp.store_id
  WHERE pp.is_active IS TRUE AND pp.approval_status = 'approved'
    AND s.is_published IS TRUE AND s.approval_status = 'approved'
    AND (nullif(btrim(p_place), '') IS NULL OR pp.city ILIKE '%' || btrim(p_place) || '%'
         OR pp.neighborhood ILIKE '%' || btrim(p_place) || '%')
    AND (nullif(btrim(p_category), '') IS NULL OR pp.category = btrim(p_category))
    AND (p_group_size IS NULL OR pp.capacity IS NOT NULL AND pp.capacity >= p_group_size)
    AND (p_max_price IS NULL OR pp.min_price IS NOT NULL AND pp.min_price <= p_max_price)
    AND (nullif(btrim(p_context), '') IS NULL OR btrim(p_context) = ANY(pp.entry_contexts))
  ORDER BY pp.city, pp.neighborhood, pp.category, pp.title;
$function$;
CREATE OR REPLACE FUNCTION public.get_featured_partner_for_entry(
  p_context text DEFAULT 'general'::text
)
RETURNS TABLE(title text, category text, description text, city text, neighborhood text,
              min_price numeric, max_price numeric, capacity integer, cover_url text,
              catalog_url text, store_name text, master_note text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  SELECT pp.title, pp.category, pp.description, pp.city, pp.neighborhood,
         pp.min_price, pp.max_price, pp.capacity, pp.cover_url,
         '/web.html?loja=' || s.slug, s.name, pp.welcome_feature_note
  FROM public.partner_profiles pp
  JOIN public.stores s ON s.id = pp.store_id
  WHERE pp.is_active IS TRUE AND pp.welcome_featured IS TRUE
    AND pp.approval_status = 'approved'
    AND s.is_published IS TRUE AND s.approval_status = 'approved'
    AND btrim(p_context) = ANY(pp.entry_contexts)
  ORDER BY pp.welcome_feature_priority, pp.title
  LIMIT 1;
$function$;

-- Public read is intentionally a function, never a table-wide anonymous SELECT.
CREATE FUNCTION public.get_qr_nearby_partners(
  p_store_slug text,
  p_origin_key text DEFAULT NULL,
  p_radius_km numeric DEFAULT 25,
  p_limit integer DEFAULT 12
)
RETURNS TABLE (
  partner_type text,
  name text,
  description text,
  category text,
  city text,
  neighborhood text,
  cover_url text,
  catalog_slug text,
  destination_url text,
  promo_text text,
  distance_km numeric
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
WITH origin AS (
  SELECT s.id AS store_id,
         CASE WHEN p_origin_key IS NULL THEN sl.latitude ELSE qo.latitude END AS latitude,
         CASE WHEN p_origin_key IS NULL THEN sl.longitude ELSE qo.longitude END AS longitude
  FROM public.stores s
  LEFT JOIN public.store_locations sl ON sl.store_id = s.id
  LEFT JOIN public.store_qr_origins qo
    ON qo.store_id = s.id AND qo.origin_key = lower(trim(p_origin_key)) AND qo.is_active
  WHERE s.slug = lower(trim(p_store_slug))
    AND s.is_published = true
    AND s.approval_status = 'approved'
    AND (p_origin_key IS NULL OR qo.id IS NOT NULL)
), candidates AS (
  SELECT 'hosted_store'::text AS partner_type,
         pp.title AS name,
         pp.description,
         pp.category,
         coalesce(nullif(pp.city,''), pl.city) AS city,
         coalesce(nullif(pp.neighborhood,''), pl.neighborhood) AS neighborhood,
         pp.cover_url,
         ps.slug AS catalog_slug,
         NULL::text AS destination_url,
         ''::text AS promo_text,
         2 * 6371.0088 * asin(sqrt(least(1::numeric, greatest(0::numeric,
           power(sin(radians((pl.latitude - o.latitude)::double precision) / 2), 2)
           + cos(radians(o.latitude::double precision))
           * cos(radians(pl.latitude::double precision))
           * power(sin(radians((pl.longitude - o.longitude)::double precision) / 2), 2)
         )))) AS distance_km
  FROM origin o
  JOIN public.partner_profiles pp ON pp.is_active AND pp.approval_status = 'approved'
  JOIN public.stores ps ON ps.id = pp.store_id
    AND ps.is_published AND ps.approval_status = 'approved' AND ps.id <> o.store_id
  JOIN public.store_locations pl ON pl.store_id = ps.id
  WHERE o.latitude IS NOT NULL AND o.longitude IS NOT NULL
    AND pl.latitude IS NOT NULL AND pl.longitude IS NOT NULL
  UNION ALL
  SELECT 'external'::text AS partner_type,
         ep.title AS name,
         ep.description,
         ep.category,
         ep.city,
         ep.neighborhood,
         ep.cover_url,
         NULL::text AS catalog_slug,
         ep.destination_url,
         ep.promo_text,
         2 * 6371.0088 * asin(sqrt(least(1::numeric, greatest(0::numeric,
           power(sin(radians((ep.latitude - o.latitude)::double precision) / 2), 2)
           + cos(radians(o.latitude::double precision))
           * cos(radians(ep.latitude::double precision))
           * power(sin(radians((ep.longitude - o.longitude)::double precision) / 2), 2)
         )))) AS distance_km
  FROM origin o
  JOIN public.external_partner_profiles ep ON ep.is_active AND ep.approval_status = 'approved'
  WHERE o.latitude IS NOT NULL AND o.longitude IS NOT NULL
)
SELECT c.partner_type, c.name, c.description, c.category, c.city, c.neighborhood,
       c.cover_url, c.catalog_slug, c.destination_url, c.promo_text,
       round(c.distance_km::numeric, 1) AS distance_km
FROM candidates c
WHERE c.distance_km <= least(greatest(coalesce(p_radius_km,25),0.1),50)
ORDER BY c.distance_km, c.name
LIMIT least(greatest(coalesce(p_limit,12),1),50);
$function$;
REVOKE ALL ON FUNCTION public.get_qr_nearby_partners(text,text,numeric,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_qr_nearby_partners(text,text,numeric,integer) TO anon, authenticated;

COMMENT ON TABLE public.store_locations IS 'Private saved establishment coordinates; public access is via get_qr_nearby_partners only.';
COMMENT ON TABLE public.store_qr_origins IS 'Private explicitly configured QR pins; QR links carry origin_key, never visitor GPS.';
COMMENT ON TABLE public.external_partner_profiles IS 'Private owner-managed external partner profile. Anonymous discovery is through the restricted proximity RPC.';
COMMENT ON FUNCTION public.get_qr_nearby_partners(text,text,numeric,integer) IS 'QR-origin proximity lookup. Resolves saved store or named pin; returns approved public fields only and never accepts visitor coordinates.';