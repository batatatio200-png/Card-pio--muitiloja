-- ISOLATED TEST ONLY: run via execute_sql against ejsiymcevzdxeefptvmq.
-- Replay the 061 -> 062 contract in a fresh shadow schema. Synthetic rows only;
-- this script never alters public tables and ends in ROLLBACK.
BEGIN;
DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname='partner_guide_context_replay_20261123') THEN
    RAISE EXCEPTION 'Replay schema already exists; stop instead of reusing it';
  END IF;
END
$guard$;
CREATE SCHEMA partner_guide_context_replay_20261123;
GRANT USAGE ON SCHEMA partner_guide_context_replay_20261123 TO anon, authenticated;

CREATE TABLE partner_guide_context_replay_20261123.stores (
  id uuid PRIMARY KEY, name text NOT NULL, slug text NOT NULL UNIQUE,
  owner_user_id uuid NOT NULL, approval_status text NOT NULL,
  is_published boolean NOT NULL DEFAULT false
);
CREATE TABLE partner_guide_context_replay_20261123.store_members (
  store_id uuid NOT NULL REFERENCES partner_guide_context_replay_20261123.stores(id) ON DELETE CASCADE,
  user_id uuid NOT NULL, role text NOT NULL, PRIMARY KEY(store_id,user_id)
);
CREATE FUNCTION partner_guide_context_replay_20261123.is_store_member(p_store_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT EXISTS (SELECT 1 FROM partner_guide_context_replay_20261123.store_members m
 WHERE m.store_id=p_store_id AND m.user_id=nullif(current_setting('request.jwt.claim.sub',true),'')::uuid) $fn$;
CREATE FUNCTION partner_guide_context_replay_20261123.is_store_admin(p_store_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT EXISTS (SELECT 1 FROM partner_guide_context_replay_20261123.store_members m
 WHERE m.store_id=p_store_id AND m.user_id=nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
 AND m.role IN ('owner','admin')) $fn$;
CREATE FUNCTION partner_guide_context_replay_20261123.is_platform_admin()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid='77000000-0000-4000-8000-000000000099'::uuid $fn$;
REVOKE ALL ON FUNCTION partner_guide_context_replay_20261123.is_store_member(uuid),
 partner_guide_context_replay_20261123.is_store_admin(uuid),
 partner_guide_context_replay_20261123.is_platform_admin() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION partner_guide_context_replay_20261123.is_store_member(uuid),
 partner_guide_context_replay_20261123.is_store_admin(uuid),
 partner_guide_context_replay_20261123.is_platform_admin() TO authenticated;

-- 061 shadow baseline.
CREATE TABLE partner_guide_context_replay_20261123.partner_profiles (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 store_id uuid NOT NULL UNIQUE REFERENCES partner_guide_context_replay_20261123.stores(id) ON DELETE CASCADE,
 category text NOT NULL CHECK(category IN ('hospedagem','camping','barraca','beleza','lazer','mesa','outro')),
 title text NOT NULL CHECK(length(trim(title)) BETWEEN 1 AND 100),
 description text NOT NULL DEFAULT '' CHECK(length(description)<=1000),
 city text NOT NULL CHECK(length(trim(city)) BETWEEN 1 AND 100),
 neighborhood text NOT NULL DEFAULT '' CHECK(length(neighborhood)<=100),
 min_price numeric(10,2) CHECK(min_price IS NULL OR min_price>=0),
 max_price numeric(10,2) CHECK(max_price IS NULL OR max_price>=0),
 capacity integer CHECK(capacity IS NULL OR capacity BETWEEN 1 AND 10000),
 cover_url text CHECK(cover_url IS NULL OR cover_url ~ '^https://'),
 catalog_url text CHECK(catalog_url IS NULL OR catalog_url ~ '^https://'),
 is_active boolean NOT NULL DEFAULT false,
 created_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT partner_profiles_price_range_check CHECK(min_price IS NULL OR max_price IS NULL OR max_price>=min_price)
);
ALTER TABLE partner_guide_context_replay_20261123.partner_profiles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE partner_guide_context_replay_20261123.partner_profiles FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON TABLE partner_guide_context_replay_20261123.partner_profiles TO authenticated;
CREATE POLICY partner_profiles_member_read ON partner_guide_context_replay_20261123.partner_profiles
 FOR SELECT TO authenticated USING(partner_guide_context_replay_20261123.is_store_member(store_id));
CREATE POLICY partner_profiles_admin_manage ON partner_guide_context_replay_20261123.partner_profiles
 FOR ALL TO authenticated
 USING(partner_guide_context_replay_20261123.is_store_admin(store_id))
 WITH CHECK(partner_guide_context_replay_20261123.is_store_admin(store_id));
CREATE FUNCTION partner_guide_context_replay_20261123.get_public_partner_guide(
 p_place text DEFAULT NULL,p_category text DEFAULT NULL,p_group_size integer DEFAULT NULL,p_max_price numeric DEFAULT NULL)
RETURNS TABLE(title text,category text,description text,city text,neighborhood text,min_price numeric,max_price numeric,
 capacity integer,cover_url text,catalog_url text,store_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT pp.title,pp.category,pp.description,pp.city,pp.neighborhood,pp.min_price,pp.max_price,
pp.capacity,pp.cover_url,pp.catalog_url,s.name FROM partner_guide_context_replay_20261123.partner_profiles pp
JOIN partner_guide_context_replay_20261123.stores s ON s.id=pp.store_id
WHERE pp.is_active IS TRUE AND s.is_published IS TRUE AND s.approval_status='approved'
ORDER BY pp.city,pp.neighborhood,pp.category,pp.title $fn$;
CREATE FUNCTION partner_guide_context_replay_20261123.is_partner_store_public(p_store_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT EXISTS (SELECT 1 FROM partner_guide_context_replay_20261123.stores s
 WHERE s.id=p_store_id AND s.is_published IS TRUE AND s.approval_status='approved') $fn$;
REVOKE ALL ON FUNCTION partner_guide_context_replay_20261123.is_partner_store_public(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION partner_guide_context_replay_20261123.get_public_partner_guide(text,text,integer,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION partner_guide_context_replay_20261123.get_public_partner_guide(text,text,integer,numeric) TO anon,authenticated;

INSERT INTO partner_guide_context_replay_20261123.stores VALUES
 ('77000000-0000-4000-8000-000000000001','Synthetic approved','synthetic-approved','77000000-0000-4000-8000-000000000011','approved',true),
 ('77000000-0000-4000-8000-000000000002','Synthetic pending','synthetic-pending','77000000-0000-4000-8000-000000000012','pending',true);
INSERT INTO partner_guide_context_replay_20261123.store_members VALUES
 ('77000000-0000-4000-8000-000000000001','77000000-0000-4000-8000-000000000011','admin'),
 ('77000000-0000-4000-8000-000000000001','77000000-0000-4000-8000-000000000013','member');
INSERT INTO partner_guide_context_replay_20261123.partner_profiles
 (id,store_id,category,title,description,city,neighborhood,min_price,max_price,capacity,cover_url,catalog_url,is_active)
VALUES ('77000000-0000-4000-8000-000000000101','77000000-0000-4000-8000-000000000001','lazer',
 'Synthetic beach partner','Public synthetic description','Bertioga','Praia',10,100,12,
 'https://example.test/cover.jpg','https://example.test/catalog',true);

-- 062 shadow replay; SQL intentionally mirrors the canonical tracked migration.
ALTER TABLE partner_guide_context_replay_20261123.partner_profiles
 ADD COLUMN entry_contexts text[] NOT NULL DEFAULT ARRAY['general']::text[],
 ADD COLUMN welcome_featured boolean NOT NULL DEFAULT false,
 ADD COLUMN welcome_feature_priority integer NOT NULL DEFAULT 100,
 ADD COLUMN welcome_feature_note text NOT NULL DEFAULT '';
ALTER TABLE partner_guide_context_replay_20261123.partner_profiles
 ADD CONSTRAINT partner_profiles_entry_contexts_check
 CHECK(cardinality(entry_contexts) BETWEEN 1 AND 10 AND entry_contexts <@ ARRAY['general','table','restaurant','lodging','beach','camping','event']::text[]),
 ADD CONSTRAINT partner_profiles_feature_note_length_check CHECK(length(welcome_feature_note)<=240);
CREATE FUNCTION partner_guide_context_replay_20261123.guard_partner_master_fields()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$ BEGIN
 IF TG_OP='INSERT' THEN
  IF (NEW.welcome_featured OR NEW.welcome_feature_priority<>100 OR NEW.welcome_feature_note<>'')
     AND NOT partner_guide_context_replay_20261123.is_platform_admin() THEN
   RAISE EXCEPTION 'Only platform admins can curate welcome features';
  END IF;
 ELSIF NEW.welcome_featured IS DISTINCT FROM OLD.welcome_featured
    OR NEW.welcome_feature_priority IS DISTINCT FROM OLD.welcome_feature_priority
    OR NEW.welcome_feature_note IS DISTINCT FROM OLD.welcome_feature_note THEN
  IF NOT partner_guide_context_replay_20261123.is_platform_admin() THEN
   RAISE EXCEPTION 'Only platform admins can curate welcome features';
  END IF;
 END IF;
 RETURN NEW;
END; $fn$;
REVOKE ALL ON FUNCTION partner_guide_context_replay_20261123.guard_partner_master_fields() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER partner_profiles_guard_master_fields BEFORE INSERT OR UPDATE
 ON partner_guide_context_replay_20261123.partner_profiles FOR EACH ROW
 EXECUTE FUNCTION partner_guide_context_replay_20261123.guard_partner_master_fields();
CREATE POLICY partner_profiles_master_manage ON partner_guide_context_replay_20261123.partner_profiles
 FOR ALL TO authenticated
 USING(partner_guide_context_replay_20261123.is_platform_admin())
 WITH CHECK(partner_guide_context_replay_20261123.is_platform_admin());
REVOKE SELECT ON partner_guide_context_replay_20261123.partner_profiles FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION partner_guide_context_replay_20261123.is_partner_store_public(uuid) FROM PUBLIC,anon,authenticated;

-- Exact-arity context RPC preserves the legacy four-argument overload.
CREATE FUNCTION partner_guide_context_replay_20261123.get_public_partner_guide(
 p_place text,p_category text,p_group_size integer,p_max_price numeric,p_context text)
RETURNS TABLE(title text,category text,description text,city text,neighborhood text,min_price numeric,max_price numeric,
 capacity integer,cover_url text,catalog_url text,store_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT pp.title,pp.category,pp.description,pp.city,pp.neighborhood,pp.min_price,pp.max_price,
 pp.capacity,pp.cover_url,pp.catalog_url,s.name
 FROM partner_guide_context_replay_20261123.partner_profiles pp
 JOIN partner_guide_context_replay_20261123.stores s ON s.id=pp.store_id
 WHERE pp.is_active IS TRUE AND s.is_published IS TRUE AND s.approval_status='approved'
 AND (nullif(btrim(p_place),'') IS NULL OR pp.city ILIKE '%'||btrim(p_place)||'%' OR pp.neighborhood ILIKE '%'||btrim(p_place)||'%')
 AND (nullif(btrim(p_category),'') IS NULL OR pp.category=btrim(p_category))
 AND (p_group_size IS NULL OR pp.capacity IS NOT NULL AND pp.capacity>=p_group_size)
 AND (p_max_price IS NULL OR pp.min_price IS NOT NULL AND pp.min_price<=p_max_price)
 AND (nullif(btrim(p_context),'') IS NULL OR btrim(p_context)=ANY(pp.entry_contexts))
 ORDER BY pp.city,pp.neighborhood,pp.category,pp.title $fn$;
CREATE FUNCTION partner_guide_context_replay_20261123.get_featured_partner_for_entry(p_context text DEFAULT 'general')
RETURNS TABLE(title text,category text,description text,city text,neighborhood text,min_price numeric,max_price numeric,
 capacity integer,cover_url text,catalog_url text,store_name text,master_note text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT pp.title,pp.category,pp.description,pp.city,pp.neighborhood,pp.min_price,pp.max_price,
 pp.capacity,pp.cover_url,pp.catalog_url,s.name,pp.welcome_feature_note
 FROM partner_guide_context_replay_20261123.partner_profiles pp
 JOIN partner_guide_context_replay_20261123.stores s ON s.id=pp.store_id
 WHERE pp.is_active IS TRUE AND pp.welcome_featured IS TRUE
 AND s.is_published IS TRUE AND s.approval_status='approved'
 AND btrim(p_context)=ANY(pp.entry_contexts)
 ORDER BY pp.welcome_feature_priority,pp.title LIMIT 1 $fn$;
REVOKE ALL ON FUNCTION partner_guide_context_replay_20261123.get_public_partner_guide(text,text,integer,numeric,text),
 partner_guide_context_replay_20261123.get_featured_partner_for_entry(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION partner_guide_context_replay_20261123.get_public_partner_guide(text,text,integer,numeric,text),
 partner_guide_context_replay_20261123.get_featured_partner_for_entry(text) TO anon,authenticated;
UPDATE partner_guide_context_replay_20261123.partner_profiles
 SET entry_contexts=ARRAY['general','beach']::text[] WHERE title='Synthetic beach partner';

DO $checks$
DECLARE n integer; failed boolean:=false; result_name text;
BEGIN
 IF has_table_privilege('anon','partner_guide_context_replay_20261123.partner_profiles','SELECT') THEN
  RAISE EXCEPTION 'anon direct SELECT must remain denied';
 END IF;
 IF NOT has_function_privilege('anon','partner_guide_context_replay_20261123.get_public_partner_guide(text,text,integer,numeric)','EXECUTE')
 OR NOT has_function_privilege('anon','partner_guide_context_replay_20261123.get_public_partner_guide(text,text,integer,numeric,text)','EXECUTE')
 OR NOT has_function_privilege('anon','partner_guide_context_replay_20261123.get_featured_partner_for_entry(text)','EXECUTE') THEN
  RAISE EXCEPTION 'Allowlisted public RPC grants missing';
 END IF;
 IF has_function_privilege('anon','partner_guide_context_replay_20261123.is_partner_store_public(uuid)','EXECUTE')
 OR has_function_privilege('authenticated','partner_guide_context_replay_20261123.guard_partner_master_fields()','EXECUTE') THEN
  RAISE EXCEPTION 'Internal helper/trigger function execute leaked';
 END IF;
 IF (SELECT pronargdefaults FROM pg_proc WHERE oid='partner_guide_context_replay_20261123.get_public_partner_guide(text,text,integer,numeric)'::regprocedure)<>4
 OR (SELECT pronargdefaults FROM pg_proc WHERE oid='partner_guide_context_replay_20261123.get_public_partner_guide(text,text,integer,numeric,text)'::regprocedure)<>0 THEN
  RAISE EXCEPTION 'Partner-guide RPC overload defaults are ambiguous';
 END IF;
 result_name:=pg_get_function_result('partner_guide_context_replay_20261123.get_public_partner_guide(text,text,integer,numeric,text)'::regprocedure);
 IF position('store_id' IN result_name)>0 OR position('owner_user_id' IN result_name)>0 OR position('latitude' IN result_name)>0 THEN
  RAISE EXCEPTION 'Public context RPC result includes a private identifier or coordinate';
 END IF;
 IF (SELECT count(*) FROM partner_guide_context_replay_20261123.get_public_partner_guide(NULL,NULL,NULL,NULL))<>1
 OR (SELECT count(*) FROM partner_guide_context_replay_20261123.get_public_partner_guide(NULL,NULL,NULL,NULL,'beach'))<>1
 OR (SELECT count(*) FROM partner_guide_context_replay_20261123.get_public_partner_guide(NULL,NULL,NULL,NULL,'lodging'))<>0 THEN
  RAISE EXCEPTION 'Legacy or context-filtered public guide result is incorrect';
 END IF;
 SELECT count(*) INTO n FROM pg_policies WHERE schemaname='partner_guide_context_replay_20261123' AND tablename='partner_profiles';
 IF n<>3 THEN RAISE EXCEPTION 'Expected member, store-admin and platform-admin policies; got %',n; END IF;
 failed:=false;
 BEGIN UPDATE partner_guide_context_replay_20261123.partner_profiles SET entry_contexts=ARRAY['unknown'] WHERE title='Synthetic beach partner';
 EXCEPTION WHEN check_violation THEN failed:=true; END;
 IF NOT failed THEN RAISE EXCEPTION 'Unknown context passed the allowlist constraint'; END IF;
 failed:=false;
 BEGIN UPDATE partner_guide_context_replay_20261123.partner_profiles SET welcome_feature_note=repeat('x',241) WHERE title='Synthetic beach partner';
 EXCEPTION WHEN check_violation THEN failed:=true; END;
 IF NOT failed THEN RAISE EXCEPTION 'Oversized curated note passed its constraint'; END IF;
END
$checks$;

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='77000000-0000-4000-8000-000000000011';
DO $store_admin$
DECLARE denied boolean:=false;
BEGIN
 BEGIN UPDATE partner_guide_context_replay_20261123.partner_profiles SET welcome_featured=true
  WHERE title='Synthetic beach partner';
 EXCEPTION WHEN OTHERS THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Store admin changed platform-curated fields'; END IF;
END
$store_admin$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='77000000-0000-4000-8000-000000000099';
UPDATE partner_guide_context_replay_20261123.partner_profiles
 SET welcome_featured=true,welcome_feature_priority=10,welcome_feature_note='Synthetic curated note'
 WHERE title='Synthetic beach partner';
DO $master$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM partner_guide_context_replay_20261123.get_featured_partner_for_entry('beach')
   WHERE title='Synthetic beach partner' AND master_note='Synthetic curated note') THEN
  RAISE EXCEPTION 'Platform admin could not curate a public featured result';
 END IF;
END
$master$;
RESET ROLE;

SET LOCAL ROLE anon;
DO $anon$
DECLARE denied boolean:=false; n integer;
BEGIN
 BEGIN PERFORM 1 FROM partner_guide_context_replay_20261123.partner_profiles;
 EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'anon read shadow base table unexpectedly succeeded'; END IF;
 SELECT count(*) INTO n FROM partner_guide_context_replay_20261123.get_public_partner_guide(NULL,NULL,NULL,NULL,'beach');
 IF n<>1 THEN RAISE EXCEPTION 'anon could not call the narrow public context RPC'; END IF;
END
$anon$;
RESET ROLE;
ROLLBACK;
