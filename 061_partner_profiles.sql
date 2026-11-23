-- Canonical partner directory foundation.
-- Reconstructed from the first authoritative isolated-test migration
-- 20261122220714 (partner_guide_phase2_test); see docs/partner-profiles-migration-evidence.md.
-- This is a one-time migration: refuse an out-of-band table instead of silently
-- accepting a possibly incompatible schema.
DO $preflight$
BEGIN
  IF to_regclass('public.partner_profiles') IS NOT NULL THEN
    RAISE EXCEPTION 'public.partner_profiles already exists; reconcile the existing schema before applying 061_partner_profiles.sql';
  END IF;
END
$preflight$;

CREATE TABLE public.partner_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL UNIQUE REFERENCES public.stores(id) ON DELETE CASCADE,
  category text NOT NULL CHECK (category IN (
    'hospedagem', 'camping', 'barraca', 'beleza', 'lazer', 'mesa', 'outro'
  )),
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 100),
  description text NOT NULL DEFAULT '' CHECK (length(description) <= 1000),
  city text NOT NULL CHECK (length(trim(city)) BETWEEN 1 AND 100),
  neighborhood text NOT NULL DEFAULT '' CHECK (length(neighborhood) <= 100),
  min_price numeric(10,2) CHECK (min_price IS NULL OR min_price >= 0),
  max_price numeric(10,2) CHECK (max_price IS NULL OR max_price >= 0),
  capacity integer CHECK (capacity IS NULL OR capacity BETWEEN 1 AND 10000),
  cover_url text CHECK (cover_url IS NULL OR cover_url ~ '^https://'),
  catalog_url text CHECK (catalog_url IS NULL OR catalog_url ~ '^https://'),
  is_active boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT partner_profiles_price_range_check
    CHECK (min_price IS NULL OR max_price IS NULL OR max_price >= min_price)
);

CREATE INDEX partner_profiles_public_filter_idx
  ON public.partner_profiles (category, city, neighborhood, min_price, capacity)
  WHERE is_active;

ALTER TABLE public.partner_profiles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.partner_profiles FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.partner_profiles TO authenticated;

-- Keep the historical predicate for compatibility with the following guide
-- migration, but do not expose a direct approval-status oracle to anon.
CREATE OR REPLACE FUNCTION public.is_partner_store_public(p_store_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.stores s
    WHERE s.id = p_store_id
      AND s.is_published IS TRUE
      AND s.approval_status = 'approved'
  )
$function$;
REVOKE ALL ON FUNCTION public.is_partner_store_public(uuid) FROM PUBLIC, anon, authenticated;

CREATE POLICY partner_profiles_member_read ON public.partner_profiles
FOR SELECT TO authenticated
USING (public.is_store_member(store_id));

CREATE POLICY partner_profiles_admin_manage ON public.partner_profiles
FOR ALL TO authenticated
USING (
  public.is_store_admin(store_id)
  AND EXISTS (
    SELECT 1 FROM public.stores s
    WHERE s.id = partner_profiles.store_id
      AND s.approval_status = 'approved'
  )
)
WITH CHECK (
  public.is_store_admin(store_id)
  AND EXISTS (
    SELECT 1 FROM public.stores s
    WHERE s.id = partner_profiles.store_id
      AND s.approval_status = 'approved'
  )
);

-- Anonymous discovery receives only an allowlisted projection from active
-- profiles belonging to approved, published stores; there is no anon table grant.
CREATE OR REPLACE FUNCTION public.get_public_partner_guide(
  p_place text DEFAULT NULL,
  p_category text DEFAULT NULL,
  p_group_size integer DEFAULT NULL,
  p_max_price numeric DEFAULT NULL
)
RETURNS TABLE(
  title text, category text, description text, city text, neighborhood text,
  min_price numeric, max_price numeric, capacity integer, cover_url text,
  catalog_url text, store_name text
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  SELECT pp.title, pp.category, pp.description, pp.city, pp.neighborhood,
         pp.min_price, pp.max_price, pp.capacity, pp.cover_url, pp.catalog_url,
         s.name
  FROM public.partner_profiles pp
  JOIN public.stores s ON s.id = pp.store_id
  WHERE pp.is_active IS TRUE
    AND s.is_published IS TRUE
    AND s.approval_status = 'approved'
    AND (nullif(btrim(p_place), '') IS NULL
         OR pp.city ILIKE '%' || btrim(p_place) || '%'
         OR pp.neighborhood ILIKE '%' || btrim(p_place) || '%')
    AND (nullif(btrim(p_category), '') IS NULL OR pp.category = btrim(p_category))
    AND (p_group_size IS NULL OR (pp.capacity IS NOT NULL AND pp.capacity >= p_group_size))
    AND (p_max_price IS NULL OR (pp.min_price IS NOT NULL AND pp.min_price <= p_max_price))
  ORDER BY pp.city, pp.neighborhood, pp.category, pp.title
$function$;
REVOKE ALL ON FUNCTION public.get_public_partner_guide(text,text,integer,numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_public_partner_guide(text,text,integer,numeric) TO anon, authenticated;

COMMENT ON TABLE public.partner_profiles IS
  'One opt-in partner directory listing per store; public discovery is through the restricted get_public_partner_guide RPC.';
