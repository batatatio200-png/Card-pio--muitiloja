-- 079: Master-only partner administration, opt-in rollout, and safe defaults.
-- Apply only after isolated runtime/security tests. Rollout remains disabled until the Master explicitly configures and enables it.

DO $preflight$
BEGIN
  IF to_regclass('public.stores') IS NULL OR to_regclass('public.partner_profiles') IS NULL
     OR to_regclass('public.external_partner_profiles') IS NULL
     OR to_regclass('public.store_locations') IS NULL OR to_regclass('public.store_qr_origins') IS NULL
     OR to_regprocedure('public.is_platform_admin()') IS NULL THEN
    RAISE EXCEPTION '079 requires audited partner/location tables and the existing is_platform_admin() guard';
  END IF;
END $preflight$;

-- No rows means disabled. The RPC deliberately permits only the Tio Batata slug for this rollout.
CREATE TABLE IF NOT EXISTS public.partner_feature_flags (
  store_id uuid PRIMARY KEY REFERENCES public.stores(id) ON DELETE CASCADE,
  is_enabled boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.partner_feature_flags ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.partner_feature_flags FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.partner_feature_flags FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.is_partner_module_enabled()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' SET row_security = off
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.partner_feature_flags f
    JOIN public.stores s ON s.id=f.store_id
    WHERE s.slug='tio-batata' AND f.is_enabled IS TRUE)
$function$;
REVOKE ALL ON FUNCTION public.is_partner_module_enabled() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.is_partner_module_enabled() TO anon, authenticated;

-- Keep profile tables inaccessible to store admins and partner owners; only platform owner sees/mutates.
DROP POLICY IF EXISTS partner_profiles_admin_manage ON public.partner_profiles;
DROP POLICY IF EXISTS partner_profiles_member_read ON public.partner_profiles;
DROP POLICY IF EXISTS partner_profiles_master_manage ON public.partner_profiles;
CREATE POLICY partner_profiles_master_manage ON public.partner_profiles FOR ALL TO authenticated
  USING (public.is_platform_admin()) WITH CHECK (public.is_platform_admin());
DROP POLICY IF EXISTS external_partner_profiles_owner_read ON public.external_partner_profiles;
CREATE POLICY external_partner_profiles_master_read ON public.external_partner_profiles FOR SELECT TO authenticated
  USING (public.is_platform_admin());
REVOKE INSERT, UPDATE, DELETE ON public.external_partner_profiles FROM authenticated;

-- Ensure all status writes go through the Master; partner owners/store admins have no review path.
UPDATE public.partner_profiles SET approval_status='suspended',is_active=false WHERE approval_status='rejected';
UPDATE public.external_partner_profiles SET approval_status='suspended',is_active=false WHERE approval_status='rejected';
ALTER TABLE public.partner_profiles DROP CONSTRAINT IF EXISTS partner_profiles_location_approval_status_check;
ALTER TABLE public.partner_profiles ADD CONSTRAINT partner_profiles_location_approval_status_check
  CHECK (approval_status IN ('pending','approved','suspended'));
ALTER TABLE public.external_partner_profiles DROP CONSTRAINT IF EXISTS external_partner_profiles_approval_status_check;
ALTER TABLE public.external_partner_profiles ADD CONSTRAINT external_partner_profiles_approval_status_check
  CHECK (approval_status IN ('pending','approved','suspended'));

CREATE OR REPLACE FUNCTION public.guard_partner_profile_approval()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can change partner profiles'; END IF;
 IF NEW.is_active AND (NEW.approval_status <> 'approved' OR NOT public.is_partner_module_enabled()) THEN
   RAISE EXCEPTION 'Enable the Tio Batata partner module and approve the profile before activation';
 END IF;
 RETURN NEW;
END; $function$;
REVOKE ALL ON FUNCTION public.guard_partner_profile_approval() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.guard_external_partner_admin()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can change external partners'; END IF;
 IF NEW.is_active AND (NEW.approval_status <> 'approved' OR NOT public.is_partner_module_enabled()) THEN
   RAISE EXCEPTION 'Enable the Tio Batata partner module and approve the profile before activation';
 END IF;
 RETURN NEW;
END; $function$;
DROP TRIGGER IF EXISTS partner_profile_approval_guard ON public.partner_profiles;
CREATE TRIGGER partner_profile_approval_guard BEFORE INSERT OR UPDATE ON public.partner_profiles FOR EACH ROW EXECUTE FUNCTION public.guard_partner_profile_approval();
DROP TRIGGER IF EXISTS external_partner_profiles_master_guard ON public.external_partner_profiles;
CREATE TRIGGER external_partner_profiles_master_guard BEFORE INSERT OR UPDATE ON public.external_partner_profiles
FOR EACH ROW EXECUTE FUNCTION public.guard_external_partner_admin();
REVOKE ALL ON FUNCTION public.guard_external_partner_admin() FROM PUBLIC, anon, authenticated;

-- Retire owner-managed creation/edit/activation RPCs. Review remains Master-only.
REVOKE ALL ON FUNCTION public.create_external_partner_profile(text,text,text,text,text,numeric,numeric,text,text,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.update_external_partner_profile(uuid,text,text,text,text,text,numeric,numeric,text,text,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.set_external_partner_active(uuid,boolean) FROM PUBLIC, anon, authenticated;

-- Store location and QR-origin read/write RPCs are strictly Master-only for partner features.
CREATE OR REPLACE FUNCTION public.set_store_location(p_store_id uuid,p_latitude numeric,p_longitude numeric,p_city text,p_neighborhood text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can manage partner origins'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.stores WHERE id=p_store_id AND slug='tio-batata') THEN RAISE EXCEPTION 'Partner origin is limited to the Tio Batata rollout'; END IF;
 IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR (p_latitude IS NOT NULL AND p_latitude NOT BETWEEN -90 AND 90) OR (p_longitude IS NOT NULL AND p_longitude NOT BETWEEN -180 AND 180) THEN RAISE EXCEPTION 'Invalid coordinate pair'; END IF;
 IF p_city IS NOT NULL AND length(trim(p_city)) NOT BETWEEN 1 AND 100 OR p_neighborhood IS NOT NULL AND length(trim(p_neighborhood)) > 100 THEN RAISE EXCEPTION 'Invalid locality'; END IF;
 INSERT INTO public.store_locations(store_id,latitude,longitude,city,neighborhood,updated_at) VALUES(p_store_id,p_latitude,p_longitude,nullif(trim(p_city),''),nullif(trim(p_neighborhood),''),now())
 ON CONFLICT(store_id) DO UPDATE SET latitude=excluded.latitude,longitude=excluded.longitude,city=excluded.city,neighborhood=excluded.neighborhood,updated_at=now();
END; $function$;
REVOKE ALL ON FUNCTION public.set_store_location(uuid,numeric,numeric,text,text) FROM PUBLIC, anon; GRANT EXECUTE ON FUNCTION public.set_store_location(uuid,numeric,numeric,text,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.get_store_location_for_owner(p_store_id uuid)
RETURNS TABLE(latitude numeric,longitude numeric,city text,neighborhood text) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $function$
BEGIN IF NOT public.is_platform_admin() OR NOT EXISTS(SELECT 1 FROM public.stores WHERE id=p_store_id AND slug='tio-batata') THEN RAISE EXCEPTION 'Only the platform owner can read Tio Batata partner location'; END IF; RETURN QUERY SELECT l.latitude,l.longitude,l.city,l.neighborhood FROM public.store_locations l WHERE l.store_id=p_store_id; END; $function$;
REVOKE ALL ON FUNCTION public.get_store_location_for_owner(uuid) FROM PUBLIC, anon; GRANT EXECUTE ON FUNCTION public.get_store_location_for_owner(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.save_store_qr_origin(p_store_id uuid,p_origin_key text,p_label text,p_latitude numeric,p_longitude numeric,p_city text,p_neighborhood text,p_is_active boolean DEFAULT true)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ DECLARE v_id uuid; BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can manage partner QR origins'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores WHERE id=p_store_id AND slug='tio-batata') THEN RAISE EXCEPTION 'Partner origin is limited to the Tio Batata rollout'; END IF;
 IF p_origin_key IS NULL OR lower(trim(p_origin_key)) !~ '^[a-z0-9][a-z0-9-]{0,49}$' OR p_label IS NULL OR length(trim(p_label)) NOT BETWEEN 1 AND 80 THEN RAISE EXCEPTION 'Invalid QR origin key or label'; END IF;
 IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR (p_latitude IS NOT NULL AND p_latitude NOT BETWEEN -90 AND 90) OR (p_longitude IS NOT NULL AND p_longitude NOT BETWEEN -180 AND 180) THEN RAISE EXCEPTION 'Invalid coordinates'; END IF;
 INSERT INTO public.store_qr_origins(store_id,origin_key,label,latitude,longitude,city,neighborhood,is_active,updated_at) VALUES(p_store_id,lower(trim(p_origin_key)),trim(p_label),p_latitude,p_longitude,nullif(trim(p_city),''),nullif(trim(p_neighborhood),''),coalesce(p_is_active,false),now()) ON CONFLICT(store_id,origin_key) DO UPDATE SET label=excluded.label,latitude=excluded.latitude,longitude=excluded.longitude,city=excluded.city,neighborhood=excluded.neighborhood,is_active=excluded.is_active,updated_at=now() RETURNING id INTO v_id; RETURN v_id; END; $function$;
REVOKE ALL ON FUNCTION public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,boolean) FROM PUBLIC, anon; GRANT EXECUTE ON FUNCTION public.save_store_qr_origin(uuid,text,text,numeric,numeric,text,text,boolean) TO authenticated;
CREATE OR REPLACE FUNCTION public.get_store_qr_origins_for_owner(p_store_id uuid) RETURNS TABLE(origin_key text,label text,latitude numeric,longitude numeric,city text,neighborhood text,is_active boolean) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $function$ BEGIN IF NOT public.is_platform_admin() OR NOT EXISTS(SELECT 1 FROM public.stores WHERE id=p_store_id AND slug='tio-batata') THEN RAISE EXCEPTION 'Only the platform owner can read Tio Batata QR origins'; END IF; RETURN QUERY SELECT q.origin_key,q.label,q.latitude,q.longitude,q.city,q.neighborhood,q.is_active FROM public.store_qr_origins q WHERE q.store_id=p_store_id ORDER BY q.origin_key; END; $function$;
REVOKE ALL ON FUNCTION public.get_store_qr_origins_for_owner(uuid) FROM PUBLIC, anon; GRANT EXECUTE ON FUNCTION public.get_store_qr_origins_for_owner(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.master_partner_feature_set(p_enabled boolean) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ DECLARE v_store uuid; BEGIN IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can change partner rollout'; END IF; SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' LIMIT 1; IF v_store IS NULL THEN RAISE EXCEPTION 'Tio Batata store not found'; END IF; INSERT INTO public.partner_feature_flags(store_id,is_enabled,updated_at) VALUES(v_store,coalesce(p_enabled,false),now()) ON CONFLICT(store_id) DO UPDATE SET is_enabled=excluded.is_enabled,updated_at=now(); -- The public endpoint hard-gates this single Tio Batata feature flag; disabling it hides this pilot without mutating other stores' profiles.
END; $function$;
REVOKE ALL ON FUNCTION public.master_partner_feature_set(boolean) FROM PUBLIC, anon; GRANT EXECUTE ON FUNCTION public.master_partner_feature_set(boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.master_delete_external_partner_profile(p_profile_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ BEGIN IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can delete external partners'; END IF; DELETE FROM public.external_partner_profiles WHERE id=p_profile_id; END; $function$;
REVOKE ALL ON FUNCTION public.master_delete_external_partner_profile(uuid) FROM PUBLIC, anon; GRANT EXECUTE ON FUNCTION public.master_delete_external_partner_profile(uuid) TO authenticated;

-- Explicitly keep all public discovery disabled until the Master enables Tio Batata.
-- Hard rollout prerequisites: Tio Batata only, no defaults/seed rows.
ALTER TABLE public.external_partner_profiles
  ADD COLUMN IF NOT EXISTS ad_plan text NOT NULL DEFAULT 'partner_editable',
  ADD COLUMN IF NOT EXISTS ad_display_seconds integer NOT NULL DEFAULT 30;
ALTER TABLE public.external_partner_profiles DROP CONSTRAINT IF EXISTS external_partner_profiles_ad_plan_check;
ALTER TABLE public.external_partner_profiles ADD CONSTRAINT external_partner_profiles_ad_plan_check CHECK (ad_plan IN ('partner_editable','master_fixed'));
ALTER TABLE public.external_partner_profiles DROP CONSTRAINT IF EXISTS external_partner_profiles_ad_display_seconds_check;
ALTER TABLE public.external_partner_profiles ADD CONSTRAINT external_partner_profiles_ad_display_seconds_check CHECK (ad_display_seconds BETWEEN 5 AND 300);

CREATE TABLE public.partner_photo_teasers(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
 photo_url text NOT NULL CHECK(photo_url ~ '^https://'),
 latitude numeric(9,6) NOT NULL CHECK(latitude BETWEEN -90 AND 90),
 longitude numeric(9,6) NOT NULL CHECK(longitude BETWEEN -180 AND 180),
 display_seconds integer NOT NULL DEFAULT 30 CHECK(display_seconds BETWEEN 5 AND 300),
 is_active boolean NOT NULL DEFAULT false,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.partner_photo_teasers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.partner_photo_teasers FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.partner_photo_teasers FROM PUBLIC,anon,authenticated;
CREATE POLICY partner_photo_teasers_master_only ON public.partner_photo_teasers FOR ALL TO authenticated USING(public.is_platform_admin()) WITH CHECK(public.is_platform_admin());

CREATE OR REPLACE FUNCTION public.get_qr_nearby_partners(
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
    AND public.is_partner_module_enabled()
    AND s.slug = 'tio-batata'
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
  SELECT CASE WHEN ep.ad_plan='master_fixed' THEN 'fixed_teaser' ELSE 'external' END::text AS partner_type,
         CASE WHEN ep.ad_plan='master_fixed' THEN NULL::text ELSE ep.title END AS name,
         CASE WHEN ep.ad_plan='master_fixed' THEN NULL::text ELSE ep.description END AS description,
         CASE WHEN ep.ad_plan='master_fixed' THEN NULL::text ELSE ep.category END AS category,
         CASE WHEN ep.ad_plan='master_fixed' THEN NULL::text ELSE ep.city END AS city,
         CASE WHEN ep.ad_plan='master_fixed' THEN NULL::text ELSE ep.neighborhood END AS neighborhood,
         ep.cover_url,
         NULL::text AS catalog_slug,
         CASE WHEN ep.ad_plan='master_fixed' THEN NULL::text ELSE ep.destination_url END AS destination_url,
         CASE WHEN ep.ad_plan='master_fixed' THEN ''::text ELSE ep.promo_text END AS promo_text,
         2 * 6371.0088 * asin(sqrt(least(1::numeric, greatest(0::numeric,
           power(sin(radians((ep.latitude - o.latitude)::double precision) / 2), 2)
           + cos(radians(o.latitude::double precision))
           * cos(radians(ep.latitude::double precision))
           * power(sin(radians((ep.longitude - o.longitude)::double precision) / 2), 2)
         )))) AS distance_km
  FROM origin o
  JOIN public.external_partner_profiles ep ON ep.is_active AND ep.approval_status = 'approved'
  WHERE o.latitude IS NOT NULL AND o.longitude IS NOT NULL
  UNION ALL
  SELECT 'fixed_teaser'::text AS partner_type,
         NULL::text AS name, NULL::text AS description, NULL::text AS category,
         NULL::text AS city, NULL::text AS neighborhood, t.photo_url AS cover_url,
         NULL::text AS catalog_slug, NULL::text AS destination_url, ''::text AS promo_text,
         2 * 6371.0088 * asin(sqrt(least(1::numeric, greatest(0::numeric,
           power(sin(radians((t.latitude - o.latitude)::double precision) / 2), 2)
           + cos(radians(o.latitude::double precision)) * cos(radians(t.latitude::double precision))
           * power(sin(radians((t.longitude - o.longitude)::double precision) / 2), 2)
         )))) AS distance_km
  FROM origin o JOIN public.partner_photo_teasers t ON t.store_id=o.store_id AND t.is_active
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

-- Admin UI read API: no direct reads of sensitive location/profile tables.
CREATE OR REPLACE FUNCTION public.master_partner_admin_state()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET row_security=off AS $function$
DECLARE v_store uuid; v_state jsonb;
BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can access partner administration'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' LIMIT 1;
 IF v_store IS NULL THEN RETURN jsonb_build_object('store',null,'message','Loja não encontrada pelo slug tio-batata'); END IF;
 SELECT jsonb_build_object(
  'store',jsonb_build_object('id',s.id,'name',s.name,'slug',s.slug,'feature_enabled',coalesce(f.is_enabled,false)),
  'location',(SELECT to_jsonb(l)-'store_id' FROM public.store_locations l WHERE l.store_id=s.id),
  'origins',coalesce((SELECT jsonb_agg(to_jsonb(q)-'id'-'store_id') FROM public.store_qr_origins q WHERE q.store_id=s.id),'[]'::jsonb),
  'internal_partners',coalesce((SELECT jsonb_agg(jsonb_build_object('id',pp.id,'store_id',pp.store_id,'store_name',ps.name,'store_slug',ps.slug,'title',pp.title,'description',pp.description,'category',pp.category,'city',pp.city,'neighborhood',pp.neighborhood,'min_price',pp.min_price,'max_price',pp.max_price,'capacity',pp.capacity,'cover_url',pp.cover_url,'is_active',pp.is_active,'approval_status',pp.approval_status)) FROM public.partner_profiles pp JOIN public.stores ps ON ps.id=pp.store_id),'[]'::jsonb),
  'candidate_stores',coalesce((SELECT jsonb_agg(jsonb_build_object('id',cs.id,'name',cs.name,'slug',cs.slug)) FROM public.stores cs WHERE cs.id<>s.id AND cs.is_published AND cs.approval_status='approved' AND EXISTS(SELECT 1 FROM public.store_locations l WHERE l.store_id=cs.id AND l.latitude IS NOT NULL AND l.longitude IS NOT NULL)),'[]'::jsonb),
  'photo_teasers',coalesce((SELECT jsonb_agg(jsonb_build_object('id',t.id,'photo_url',t.photo_url,'latitude',t.latitude,'longitude',t.longitude,'display_seconds',t.display_seconds,'is_active',t.is_active)) FROM public.partner_photo_teasers t WHERE t.store_id=s.id),'[]'::jsonb),
  'external_partners',coalesce((SELECT jsonb_agg(jsonb_build_object('id',ep.id,'title',ep.title,'description',ep.description,'category',ep.category,'city',ep.city,'neighborhood',ep.neighborhood,'latitude',ep.latitude,'longitude',ep.longitude,'cover_url',ep.cover_url,'promo_text',ep.promo_text,'destination_url',ep.destination_url,'is_active',ep.is_active,'approval_status',ep.approval_status,'ad_plan',ep.ad_plan,'ad_display_seconds',ep.ad_display_seconds)) FROM public.external_partner_profiles ep),'[]'::jsonb)
 ) INTO v_state FROM public.stores s LEFT JOIN public.partner_feature_flags f ON f.store_id=s.id WHERE s.id=v_store;
 RETURN v_state;
END; $function$;
REVOKE ALL ON FUNCTION public.master_partner_admin_state() FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_partner_admin_state() TO authenticated;

CREATE OR REPLACE FUNCTION public.master_partner_feature_set(p_enabled boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store uuid;
BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can change partner rollout'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' LIMIT 1;
 IF v_store IS NULL THEN RAISE EXCEPTION 'Tio Batata store not found'; END IF;
 IF coalesce(p_enabled,false) AND NOT EXISTS(SELECT 1 FROM public.store_locations l WHERE l.store_id=v_store AND l.latitude IS NOT NULL AND l.longitude IS NOT NULL) THEN RAISE EXCEPTION 'Configure the real Tio Batata location before enabling'; END IF;
 INSERT INTO public.partner_feature_flags(store_id,is_enabled,updated_at) VALUES(v_store,coalesce(p_enabled,false),now()) ON CONFLICT(store_id) DO UPDATE SET is_enabled=excluded.is_enabled,updated_at=now();
 -- The public endpoint hard-gates this single Tio Batata feature flag; disabling it hides this pilot without mutating other stores' profiles.
END; $function$;
REVOKE ALL ON FUNCTION public.master_partner_feature_set(boolean) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_partner_feature_set(boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.master_save_internal_partner(p_store_id uuid,p_title text,p_description text,p_category text,p_city text,p_neighborhood text,p_min_price numeric,p_max_price numeric,p_capacity integer,p_cover_url text,p_status text,p_is_active boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ DECLARE v_id uuid;
BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can manage partner profiles'; END IF;
 IF NOT public.is_partner_module_enabled() THEN RAISE EXCEPTION 'Enable the Tio Batata partner module before activating listings'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s JOIN public.store_locations l ON l.store_id=s.id WHERE s.id=p_store_id AND s.is_published AND s.approval_status='approved' AND s.slug<>'tio-batata' AND l.latitude IS NOT NULL AND l.longitude IS NOT NULL) THEN RAISE EXCEPTION 'Choose an approved hosted store with a saved location'; END IF;
 IF nullif(trim(p_title),'') IS NULL OR p_category NOT IN ('hospedagem','camping','barraca','beleza','lazer','mesa','outro') OR nullif(trim(p_city),'') IS NULL OR (p_cover_url IS NOT NULL AND p_cover_url !~ '^https://') OR p_status NOT IN ('pending','approved','suspended') OR coalesce(p_is_active,false) AND p_status<>'approved' THEN RAISE EXCEPTION 'Invalid partner information'; END IF;
 INSERT INTO public.partner_profiles(store_id,title,description,category,city,neighborhood,min_price,max_price,capacity,cover_url,approval_status,is_active) VALUES(p_store_id,trim(p_title),coalesce(p_description,''),p_category,(SELECT l.city FROM public.store_locations l WHERE l.store_id=p_store_id),(SELECT l.neighborhood FROM public.store_locations l WHERE l.store_id=p_store_id),p_min_price,p_max_price,p_capacity,nullif(trim(p_cover_url),''),p_status,coalesce(p_is_active,false)) ON CONFLICT(store_id) DO UPDATE SET title=excluded.title,description=excluded.description,category=excluded.category,city=excluded.city,neighborhood=excluded.neighborhood,min_price=excluded.min_price,max_price=excluded.max_price,capacity=excluded.capacity,cover_url=excluded.cover_url,approval_status=excluded.approval_status,is_active=excluded.is_active RETURNING id INTO v_id; RETURN v_id;
END; $function$;
REVOKE ALL ON FUNCTION public.master_save_internal_partner(uuid,text,text,text,text,text,numeric,numeric,integer,text,text,boolean) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_save_internal_partner(uuid,text,text,text,text,text,numeric,numeric,integer,text,text,boolean) TO authenticated;
CREATE OR REPLACE FUNCTION public.master_delete_internal_partner(p_profile_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ BEGIN IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can remove partner profiles'; END IF; DELETE FROM public.partner_profiles WHERE id=p_profile_id; END; $function$;
REVOKE ALL ON FUNCTION public.master_delete_internal_partner(uuid) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_delete_internal_partner(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.master_save_external_partner_profile(p_profile_id uuid,p_title text,p_description text,p_category text,p_city text,p_neighborhood text,p_latitude numeric,p_longitude numeric,p_cover_url text,p_promo_text text,p_destination_url text,p_status text,p_is_active boolean,p_ad_plan text,p_ad_display_seconds integer)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ DECLARE v_id uuid;
BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can manage external partners'; END IF;
 IF NOT public.is_partner_module_enabled() THEN RAISE EXCEPTION 'Enable the Tio Batata partner module before activating partners'; END IF;
 IF nullif(trim(p_title),'') IS NULL OR p_category NOT IN ('hospedagem','camping','barraca','beleza','lazer','mesa','outro') OR nullif(trim(p_city),'') IS NULL OR p_latitude IS NULL OR p_longitude IS NULL OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 OR nullif(trim(p_destination_url),'') IS NULL OR p_destination_url !~ '^https://' OR (p_cover_url IS NOT NULL AND p_cover_url !~ '^https://') OR p_status NOT IN ('pending','approved','suspended') OR p_ad_plan NOT IN ('partner_editable','master_fixed') OR p_ad_display_seconds NOT BETWEEN 5 AND 300 OR (coalesce(p_is_active,false) AND p_status<>'approved') THEN RAISE EXCEPTION 'Invalid details, coordinates, HTTPS URL, status or ad plan'; END IF;
 IF p_profile_id IS NULL THEN INSERT INTO public.external_partner_profiles(owner_user_id,title,description,category,city,neighborhood,latitude,longitude,cover_url,promo_text,destination_url,approval_status,is_active,ad_plan,ad_display_seconds) VALUES(auth.uid(),trim(p_title),coalesce(p_description,''),p_category,trim(p_city),coalesce(p_neighborhood,''),p_latitude,p_longitude,nullif(trim(p_cover_url),''),coalesce(p_promo_text,''),p_destination_url,p_status,coalesce(p_is_active,false),p_ad_plan,p_ad_display_seconds) RETURNING id INTO v_id;
 ELSE UPDATE public.external_partner_profiles SET title=trim(p_title),description=coalesce(p_description,''),category=p_category,city=trim(p_city),neighborhood=coalesce(p_neighborhood,''),latitude=p_latitude,longitude=p_longitude,cover_url=nullif(trim(p_cover_url),''),promo_text=coalesce(p_promo_text,''),destination_url=p_destination_url,approval_status=p_status,is_active=coalesce(p_is_active,false),ad_plan=p_ad_plan,ad_display_seconds=p_ad_display_seconds,updated_at=now() WHERE id=p_profile_id RETURNING id INTO v_id; IF v_id IS NULL THEN RAISE EXCEPTION 'Partner not found'; END IF; END IF; RETURN v_id;
END; $function$;
REVOKE ALL ON FUNCTION public.master_save_external_partner_profile(uuid,text,text,text,text,text,numeric,numeric,text,text,text,text,boolean,text,integer) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_save_external_partner_profile(uuid,text,text,text,text,text,numeric,numeric,text,text,text,text,boolean,text,integer) TO authenticated;
CREATE OR REPLACE FUNCTION public.master_delete_external_partner_profile(p_profile_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ BEGIN IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can delete external partners'; END IF; DELETE FROM public.external_partner_profiles WHERE id=p_profile_id; END; $function$;
REVOKE ALL ON FUNCTION public.master_delete_external_partner_profile(uuid) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_delete_external_partner_profile(uuid) TO authenticated;

-- Partner self-registration is pending/inactive and cannot select fixed plan or publish.
CREATE OR REPLACE FUNCTION public.partner_self_register(p_title text,p_description text,p_category text,p_city text,p_neighborhood text,p_latitude numeric,p_longitude numeric,p_cover_url text,p_destination_url text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ DECLARE v_id uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF NOT public.is_partner_module_enabled() THEN RAISE EXCEPTION 'Partner sign-up is not open for the Tio Batata pilot yet'; END IF;
 IF nullif(trim(p_title),'') IS NULL OR p_category NOT IN ('hospedagem','camping','barraca','beleza','lazer','mesa','outro') OR nullif(trim(p_city),'') IS NULL OR p_latitude IS NULL OR p_longitude IS NULL OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 OR nullif(trim(p_destination_url),'') IS NULL OR p_destination_url !~ '^https://' OR (p_cover_url IS NOT NULL AND p_cover_url !~ '^https://') THEN RAISE EXCEPTION 'Valid details, coordinates and HTTPS destination are required'; END IF;
 INSERT INTO public.external_partner_profiles(owner_user_id,title,description,category,city,neighborhood,latitude,longitude,cover_url,destination_url,approval_status,is_active,ad_plan,ad_display_seconds) VALUES(auth.uid(),trim(p_title),coalesce(p_description,''),p_category,trim(p_city),coalesce(p_neighborhood,''),p_latitude,p_longitude,nullif(trim(p_cover_url),''),p_destination_url,'pending',false,'partner_editable',30) RETURNING id INTO v_id; RETURN v_id;
END; $function$;
-- Self-registration remains closed until a single-use invitation is bound to an approved prospect.
REVOKE ALL ON FUNCTION public.partner_self_register(text,text,text,text,text,numeric,numeric,text,text) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.partner_update_editable_ad(p_promo_text text,p_ad_display_seconds integer) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ BEGIN
 IF auth.uid() IS NULL OR p_ad_display_seconds NOT BETWEEN 5 AND 300 OR length(coalesce(p_promo_text,''))>240 THEN RAISE EXCEPTION 'Invalid promotion or duration'; END IF;
 UPDATE public.external_partner_profiles SET promo_text=coalesce(p_promo_text,''),ad_display_seconds=p_ad_display_seconds,updated_at=now() WHERE owner_user_id=auth.uid() AND approval_status='approved' AND ad_plan='partner_editable'; IF NOT FOUND THEN RAISE EXCEPTION 'An approved partner-editable plan is required'; END IF;
END; $function$;
REVOKE ALL ON FUNCTION public.partner_update_editable_ad(text,integer) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.partner_update_editable_ad(text,integer) TO authenticated;

-- Partner owner can read only its own account row; no table writes or store/order access.
DROP POLICY IF EXISTS external_partner_profiles_master_read ON public.external_partner_profiles;
DROP POLICY IF EXISTS external_partner_profiles_owner_read ON public.external_partner_profiles;
CREATE POLICY external_partner_profiles_owner_read ON public.external_partner_profiles FOR SELECT TO authenticated USING(owner_user_id=auth.uid() OR public.is_platform_admin());
REVOKE INSERT,UPDATE,DELETE ON public.external_partner_profiles FROM authenticated;
-- Tighten externally reachable creation/edit/activation methods from earlier draft.
REVOKE ALL ON FUNCTION public.create_external_partner_profile(text,text,text,text,text,numeric,numeric,text,text,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.update_external_partner_profile(uuid,text,text,text,text,text,numeric,numeric,text,text,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.set_external_partner_active(uuid,boolean) FROM PUBLIC,anon,authenticated;


-- A prospect is a photo-only teaser, not an active partner/account. No destination, CTA or contact fields exist.
CREATE OR REPLACE FUNCTION public.guard_partner_photo_teaser() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can manage photo teasers'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores WHERE id=NEW.store_id AND slug='tio-batata') THEN RAISE EXCEPTION 'Teasers are limited to the Tio Batata pilot'; END IF;
 IF NEW.is_active AND NOT public.is_partner_module_enabled() THEN RAISE EXCEPTION 'Enable the Tio Batata partner module first'; END IF;
 RETURN NEW; END; $function$;
CREATE TRIGGER partner_photo_teasers_guard BEFORE INSERT OR UPDATE ON public.partner_photo_teasers FOR EACH ROW EXECUTE FUNCTION public.guard_partner_photo_teaser();
REVOKE ALL ON FUNCTION public.guard_partner_photo_teaser() FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.master_save_partner_photo_teaser(p_id uuid,p_photo_url text,p_latitude numeric,p_longitude numeric,p_display_seconds integer,p_is_active boolean) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ DECLARE v_store uuid; v_id uuid; BEGIN
 IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can manage prospect teasers'; END IF;
 IF NOT public.is_partner_module_enabled() AND coalesce(p_is_active,false) THEN RAISE EXCEPTION 'Enable the Tio Batata pilot before activating a teaser'; END IF;
 IF p_photo_url IS NULL OR p_photo_url !~ '^https://' OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 OR p_display_seconds NOT BETWEEN 5 AND 300 THEN RAISE EXCEPTION 'A valid HTTPS photo, coordinates and 5–300 second duration are required'; END IF;
 SELECT id INTO v_store FROM public.stores WHERE slug='tio-batata' LIMIT 1; IF v_store IS NULL THEN RAISE EXCEPTION 'Tio Batata store not found'; END IF;
 IF p_id IS NULL THEN INSERT INTO public.partner_photo_teasers(store_id,photo_url,latitude,longitude,display_seconds,is_active) VALUES(v_store,p_photo_url,p_latitude,p_longitude,p_display_seconds,coalesce(p_is_active,false)) RETURNING id INTO v_id;
 ELSE UPDATE public.partner_photo_teasers SET photo_url=p_photo_url,latitude=p_latitude,longitude=p_longitude,display_seconds=p_display_seconds,is_active=coalesce(p_is_active,false),updated_at=now() WHERE id=p_id AND store_id=v_store RETURNING id INTO v_id; IF v_id IS NULL THEN RAISE EXCEPTION 'Teaser not found'; END IF; END IF; RETURN v_id; END; $function$;
REVOKE ALL ON FUNCTION public.master_save_partner_photo_teaser(uuid,text,numeric,numeric,integer,boolean) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_save_partner_photo_teaser(uuid,text,numeric,numeric,integer,boolean) TO authenticated;
CREATE OR REPLACE FUNCTION public.master_delete_partner_photo_teaser(p_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$ BEGIN IF NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Only the platform owner can delete teasers'; END IF; DELETE FROM public.partner_photo_teasers WHERE id=p_id AND store_id IN(SELECT id FROM public.stores WHERE slug='tio-batata'); END; $function$;
REVOKE ALL ON FUNCTION public.master_delete_partner_photo_teaser(uuid) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.master_delete_partner_photo_teaser(uuid) TO authenticated;

-- Legacy global directory endpoints are disabled to prevent partner display outside the Tio Batata QR rollout.
REVOKE ALL ON FUNCTION public.get_public_partner_guide(text,text,integer,numeric) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_public_partner_guide(text,text,integer,numeric,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_featured_partner_for_entry(text) FROM PUBLIC,anon,authenticated;
-- Public endpoints are off until Tio Batata's location/flag are explicitly configured.
