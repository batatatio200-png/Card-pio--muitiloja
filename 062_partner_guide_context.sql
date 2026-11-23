-- Canonical QR-entry context and Master-curated partner fields.
-- Reconstructed from the isolated Supabase migration history, especially
-- 20261122221104 (partner_guide_context_feature_test_v3) and the final security
-- revision 20261122222130 (partner_guide_context_api_security_test).
-- One-time additive migration: refuse drift; do not silently accept pre-existing objects.

DO $preflight$
DECLARE
  v_missing text[];
BEGIN
  IF to_regclass('public.partner_profiles') IS NULL THEN
    RAISE EXCEPTION '062 requires the canonical public.partner_profiles table from 061';
  END IF;

  SELECT array_agg(expected.column_name || ':' || expected.udt_name ORDER BY expected.column_name)
    INTO v_missing
  FROM (VALUES
    ('id','uuid'), ('store_id','uuid'), ('category','text'), ('title','text'),
    ('description','text'), ('city','text'), ('neighborhood','text'),
    ('min_price','numeric'), ('max_price','numeric'), ('capacity','int4'),
    ('cover_url','text'), ('catalog_url','text'), ('is_active','bool')
  ) AS expected(column_name,udt_name)
  WHERE NOT EXISTS (
    SELECT 1 FROM information_schema.columns c
    WHERE c.table_schema='public' AND c.table_name='partner_profiles'
      AND c.column_name=expected.column_name AND c.udt_name=expected.udt_name
  );
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '061 partner_profiles contract is missing or drifted: %', array_to_string(v_missing, ', ');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
    JOIN pg_attribute a ON a.attrelid=i.indrelid AND a.attname='store_id' AND a.attnum>0
    WHERE i.indrelid='public.partner_profiles'::regclass
      AND i.indisunique AND i.indnkeyatts=1 AND i.indkey[0]=a.attnum
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid='public.partner_profiles'::regclass AND c.contype='f'
      AND c.confrelid='public.stores'::regclass
  ) THEN
    RAISE EXCEPTION '061 store_id uniqueness/FK contract is missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_policy WHERE polrelid='public.partner_profiles'::regclass
      AND polname='partner_profiles_member_read'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_policy WHERE polrelid='public.partner_profiles'::regclass
      AND polname='partner_profiles_admin_manage'
  ) THEN
    RAISE EXCEPTION '061 store-member/admin RLS policies are missing';
  END IF;
  IF NOT has_table_privilege('authenticated','public.partner_profiles','SELECT')
     OR NOT has_function_privilege('anon','public.get_public_partner_guide(text,text,integer,numeric)','EXECUTE') THEN
    RAISE EXCEPTION '061 access contract is incomplete';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='partner_profiles'
      AND column_name IN ('entry_contexts','welcome_featured','welcome_feature_priority','welcome_feature_note')
  ) THEN
    RAISE EXCEPTION 'Partner context columns already exist; reconcile their source before applying 062';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.partner_profiles'::regclass
      AND conname IN ('partner_profiles_entry_contexts_check','partner_profiles_feature_note_length_check')
  ) THEN
    RAISE EXCEPTION 'A named 062 constraint already exists; reconcile schema drift before applying';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='public.partner_profiles'::regclass AND NOT tgisinternal
      AND tgname='partner_profiles_guard_master_fields'
  ) OR EXISTS (
    SELECT 1 FROM pg_policy
    WHERE polrelid='public.partner_profiles'::regclass
      AND polname='partner_profiles_master_manage'
  ) THEN
    RAISE EXCEPTION 'A named 062 trigger or policy already exists; reconcile schema drift before applying';
  END IF;
  IF to_regprocedure('public.guard_partner_master_fields()') IS NOT NULL
     OR to_regprocedure('public.get_public_partner_guide(text,text,integer,numeric,text)') IS NOT NULL
     OR to_regprocedure('public.get_featured_partner_for_entry(text)') IS NOT NULL THEN
    RAISE EXCEPTION 'A 062 function already exists; reconcile schema drift before applying';
  END IF;
  IF to_regprocedure('public.get_public_partner_guide(text,text,integer,numeric)') IS NULL
     OR to_regprocedure('public.is_partner_store_public(uuid)') IS NULL
     OR to_regprocedure('public.is_store_member(uuid)') IS NULL
     OR to_regprocedure('public.is_store_admin(uuid)') IS NULL
     OR to_regprocedure('public.is_platform_admin()') IS NULL THEN
    RAISE EXCEPTION '061 partner RPC/authorization dependencies are missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_class c WHERE c.oid='public.partner_profiles'::regclass AND c.relrowsecurity
  ) THEN
    RAISE EXCEPTION 'RLS must be enabled on public.partner_profiles before 062';
  END IF;
  IF has_table_privilege('anon','public.partner_profiles','SELECT') THEN
    RAISE EXCEPTION 'Anonymous direct SELECT is already granted on partner_profiles';
  END IF;
END
$preflight$;

ALTER TABLE public.partner_profiles
  ADD COLUMN entry_contexts text[] NOT NULL DEFAULT ARRAY['general']::text[],
  ADD COLUMN welcome_featured boolean NOT NULL DEFAULT false,
  ADD COLUMN welcome_feature_priority integer NOT NULL DEFAULT 100,
  ADD COLUMN welcome_feature_note text NOT NULL DEFAULT '';

ALTER TABLE public.partner_profiles
  ADD CONSTRAINT partner_profiles_entry_contexts_check
    CHECK (cardinality(entry_contexts) BETWEEN 1 AND 10
      AND entry_contexts <@ ARRAY['general','table','restaurant','lodging','beach','camping','event']::text[]),
  ADD CONSTRAINT partner_profiles_feature_note_length_check
    CHECK (length(welcome_feature_note) <= 240);

-- Store admins may maintain their opt-in listing; only platform admins may
-- change the central welcome-feature fields. No other profile fields are locked.
CREATE FUNCTION public.guard_partner_master_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF (NEW.welcome_featured OR NEW.welcome_feature_priority <> 100 OR NEW.welcome_feature_note <> '')
       AND NOT public.is_platform_admin() THEN
      RAISE EXCEPTION 'Only platform admins can curate welcome features';
    END IF;
  ELSIF NEW.welcome_featured IS DISTINCT FROM OLD.welcome_featured
     OR NEW.welcome_feature_priority IS DISTINCT FROM OLD.welcome_feature_priority
     OR NEW.welcome_feature_note IS DISTINCT FROM OLD.welcome_feature_note THEN
    IF NOT public.is_platform_admin() THEN
      RAISE EXCEPTION 'Only platform admins can curate welcome features';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.guard_partner_master_fields() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER partner_profiles_guard_master_fields
BEFORE INSERT OR UPDATE ON public.partner_profiles
FOR EACH ROW EXECUTE FUNCTION public.guard_partner_master_fields();

CREATE POLICY partner_profiles_master_manage
ON public.partner_profiles FOR ALL TO authenticated
USING (public.is_platform_admin())
WITH CHECK (public.is_platform_admin());

-- Public listing access is through allowlisted RPC projections only.
REVOKE SELECT ON public.partner_profiles FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_partner_store_public(uuid) FROM PUBLIC, anon, authenticated;

-- Keep the legacy four-argument function from 061 intact. The five-argument
-- variant has NO defaults, so exact-arity RPC calls remain unambiguous in PostgREST.
CREATE FUNCTION public.get_public_partner_guide(
  p_place text,
  p_category text,
  p_group_size integer,
  p_max_price numeric,
  p_context text
)
RETURNS TABLE(
  title text, category text, description text, city text, neighborhood text,
  min_price numeric, max_price numeric, capacity integer, cover_url text,
  catalog_url text, store_name text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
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
    AND (nullif(btrim(p_context), '') IS NULL OR btrim(p_context) = ANY(pp.entry_contexts))
  ORDER BY pp.city, pp.neighborhood, pp.category, pp.title
$function$;
REVOKE ALL ON FUNCTION public.get_public_partner_guide(text,text,integer,numeric,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_public_partner_guide(text,text,integer,numeric,text) TO anon, authenticated;

-- Public suggestion only; the RPC does not assert that an order completed.
CREATE FUNCTION public.get_featured_partner_for_entry(p_context text DEFAULT 'general')
RETURNS TABLE(
  title text, category text, description text, city text, neighborhood text,
  min_price numeric, max_price numeric, capacity integer, cover_url text,
  catalog_url text, store_name text, master_note text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT pp.title, pp.category, pp.description, pp.city, pp.neighborhood,
         pp.min_price, pp.max_price, pp.capacity, pp.cover_url, pp.catalog_url,
         s.name, pp.welcome_feature_note
  FROM public.partner_profiles pp
  JOIN public.stores s ON s.id = pp.store_id
  WHERE pp.is_active IS TRUE
    AND pp.welcome_featured IS TRUE
    AND s.is_published IS TRUE
    AND s.approval_status = 'approved'
    AND btrim(p_context) = ANY(pp.entry_contexts)
  ORDER BY pp.welcome_feature_priority, pp.title
  LIMIT 1
$function$;
REVOKE ALL ON FUNCTION public.get_featured_partner_for_entry(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_featured_partner_for_entry(text) TO anon, authenticated;

COMMENT ON COLUMN public.partner_profiles.entry_contexts IS
  'Contexts this opt-in listing can appear for: general, table, restaurant, lodging, beach, camping, event.';
COMMENT ON COLUMN public.partner_profiles.welcome_featured IS
  'Platform-curated entry suggestion; only platform admins can change this field.';
COMMENT ON FUNCTION public.get_public_partner_guide(text,text,integer,numeric,text) IS
  'Public allowlisted projection with optional entry-context filtering; no store ids, owner ids, or contacts.';
COMMENT ON FUNCTION public.get_featured_partner_for_entry(text) IS
  'Returns one platform-curated public partner suggestion for a matching entry context; it does not verify a completed order.';
