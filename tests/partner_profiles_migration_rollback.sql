-- ISOLATED TEST ONLY: run in disposable project ejsiymcevzdxeefptvmq.
-- This replays 061_partner_profiles.sql in a private test schema because the
-- isolated project's public.partner_profiles already exists. It never drops,
-- alters, or reads/writes existing public partner/store rows. All DDL and fixture
-- rows are rolled back at the end.
BEGIN;
DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname='partner_profiles_replay_20261123') THEN
    RAISE EXCEPTION 'Replay schema already exists; stop rather than reuse it';
  END IF;
END
$guard$;
CREATE SCHEMA partner_profiles_replay_20261123;
GRANT USAGE ON SCHEMA partner_profiles_replay_20261123 TO anon, authenticated;
CREATE TABLE partner_profiles_replay_20261123.stores (
  id uuid PRIMARY KEY, name text NOT NULL, approval_status text NOT NULL,
  is_published boolean NOT NULL DEFAULT false
);
CREATE TABLE partner_profiles_replay_20261123.store_members (
  store_id uuid NOT NULL REFERENCES partner_profiles_replay_20261123.stores(id) ON DELETE CASCADE,
  user_id uuid NOT NULL, role text NOT NULL, PRIMARY KEY(store_id,user_id)
);
GRANT SELECT ON partner_profiles_replay_20261123.stores,
  partner_profiles_replay_20261123.store_members TO authenticated;
CREATE FUNCTION partner_profiles_replay_20261123.is_store_member(p_store_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT EXISTS (SELECT 1 FROM partner_profiles_replay_20261123.store_members m
 WHERE m.store_id=p_store_id AND m.user_id=nullif(current_setting('request.jwt.claim.sub',true),'')::uuid) $fn$;
REVOKE ALL ON FUNCTION partner_profiles_replay_20261123.is_store_member(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION partner_profiles_replay_20261123.is_store_member(uuid) TO authenticated;
CREATE FUNCTION partner_profiles_replay_20261123.is_store_admin(p_store_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT EXISTS (SELECT 1 FROM partner_profiles_replay_20261123.store_members m
 WHERE m.store_id=p_store_id AND m.user_id=nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
 AND m.role IN ('owner','admin')) $fn$;
REVOKE ALL ON FUNCTION partner_profiles_replay_20261123.is_store_admin(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION partner_profiles_replay_20261123.is_store_admin(uuid) TO authenticated;

-- Forward replay of the canonical 061 schema in a private shadow namespace.
CREATE TABLE partner_profiles_replay_20261123.partner_profiles (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 store_id uuid NOT NULL UNIQUE REFERENCES partner_profiles_replay_20261123.stores(id) ON DELETE CASCADE,
 category text NOT NULL CHECK(category IN ('hospedagem','camping','barraca','beleza','lazer','mesa','outro')),
 title text NOT NULL CHECK(length(trim(title)) BETWEEN 1 AND 100),
 description text NOT NULL DEFAULT '' CHECK(length(description)<=1000),
 city text NOT NULL CHECK(length(trim(city)) BETWEEN 1 AND 100),
 neighborhood text NOT NULL DEFAULT '' CHECK(length(trim(neighborhood))<=100),
 min_price numeric(10,2) CHECK(min_price IS NULL OR min_price>=0),
 max_price numeric(10,2) CHECK(max_price IS NULL OR max_price>=0),
 capacity integer CHECK(capacity IS NULL OR capacity BETWEEN 1 AND 10000),
 cover_url text CHECK(cover_url IS NULL OR cover_url ~ '^https://'),
 catalog_url text CHECK(catalog_url IS NULL OR catalog_url ~ '^https://'),
 is_active boolean NOT NULL DEFAULT false, created_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT partner_profiles_price_range_check CHECK(min_price IS NULL OR max_price IS NULL OR max_price>=min_price)
);
CREATE INDEX partner_profiles_replay_idx ON partner_profiles_replay_20261123.partner_profiles
(category,city,neighborhood,min_price,capacity) WHERE is_active;
ALTER TABLE partner_profiles_replay_20261123.partner_profiles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE partner_profiles_replay_20261123.partner_profiles FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON TABLE partner_profiles_replay_20261123.partner_profiles TO authenticated;
CREATE FUNCTION partner_profiles_replay_20261123.is_partner_store_public(p_store_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT EXISTS(SELECT 1 FROM partner_profiles_replay_20261123.stores s
WHERE s.id=p_store_id AND s.is_published IS TRUE AND s.approval_status='approved') $fn$;
REVOKE ALL ON FUNCTION partner_profiles_replay_20261123.is_partner_store_public(uuid) FROM PUBLIC,anon,authenticated;
CREATE POLICY partner_profiles_member_read ON partner_profiles_replay_20261123.partner_profiles
FOR SELECT TO authenticated USING(partner_profiles_replay_20261123.is_store_member(store_id));
CREATE POLICY partner_profiles_admin_manage ON partner_profiles_replay_20261123.partner_profiles
FOR ALL TO authenticated
USING(partner_profiles_replay_20261123.is_store_admin(store_id) AND EXISTS(
 SELECT 1 FROM partner_profiles_replay_20261123.stores s WHERE s.id=partner_profiles.store_id AND s.approval_status='approved'))
WITH CHECK(partner_profiles_replay_20261123.is_store_admin(store_id) AND EXISTS(
 SELECT 1 FROM partner_profiles_replay_20261123.stores s WHERE s.id=partner_profiles.store_id AND s.approval_status='approved'));
CREATE FUNCTION partner_profiles_replay_20261123.get_public_partner_guide(
 p_place text DEFAULT NULL,p_category text DEFAULT NULL,p_group_size integer DEFAULT NULL,p_max_price numeric DEFAULT NULL)
RETURNS TABLE(title text,category text,description text,city text,neighborhood text,min_price numeric,max_price numeric,
 capacity integer,cover_url text,catalog_url text,store_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT pp.title,pp.category,pp.description,pp.city,pp.neighborhood,pp.min_price,pp.max_price,
pp.capacity,pp.cover_url,pp.catalog_url,s.name FROM partner_profiles_replay_20261123.partner_profiles pp
JOIN partner_profiles_replay_20261123.stores s ON s.id=pp.store_id
WHERE pp.is_active IS TRUE AND s.is_published IS TRUE AND s.approval_status='approved'
AND (nullif(btrim(p_place),'') IS NULL OR pp.city ILIKE '%'||btrim(p_place)||'%' OR pp.neighborhood ILIKE '%'||btrim(p_place)||'%')
AND (nullif(btrim(p_category),'') IS NULL OR pp.category=btrim(p_category))
AND (p_group_size IS NULL OR pp.capacity IS NOT NULL AND pp.capacity>=p_group_size)
AND (p_max_price IS NULL OR pp.min_price IS NOT NULL AND pp.min_price<=p_max_price)
ORDER BY pp.city,pp.neighborhood,pp.category,pp.title $fn$;
REVOKE ALL ON FUNCTION partner_profiles_replay_20261123.get_public_partner_guide(text,text,integer,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION partner_profiles_replay_20261123.get_public_partner_guide(text,text,integer,numeric) TO anon,authenticated;

INSERT INTO partner_profiles_replay_20261123.stores VALUES
('77000000-0000-4000-8000-000000000001','Approved','approved',true),
('77000000-0000-4000-8000-000000000002','Pending','pending',true);
INSERT INTO partner_profiles_replay_20261123.store_members VALUES
('77000000-0000-4000-8000-000000000001','77000000-0000-4000-8000-000000000011','admin'),
('77000000-0000-4000-8000-000000000001','77000000-0000-4000-8000-000000000012','member'),
('77000000-0000-4000-8000-000000000002','77000000-0000-4000-8000-000000000013','admin');
INSERT INTO partner_profiles_replay_20261123.partner_profiles
(id,store_id,category,title,description,city,neighborhood,min_price,max_price,capacity,cover_url,catalog_url,is_active) VALUES
('77000000-0000-4000-8000-000000000101','77000000-0000-4000-8000-000000000001','lazer','Approved listing','Synthetic','Test','Center',10,100,20,'https://example.test/c.jpg','https://example.test/menu',true),
('77000000-0000-4000-8000-000000000102','77000000-0000-4000-8000-000000000002','lazer','Pending listing','Synthetic','Test','Center',10,100,20,NULL,NULL,true);
DO $checks$
DECLARE n integer; failed boolean;
BEGIN
 IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='partner_profiles_replay_20261123.partner_profiles'::regclass) THEN RAISE EXCEPTION 'RLS missing'; END IF;
 IF has_table_privilege('anon','partner_profiles_replay_20261123.partner_profiles','SELECT') THEN RAISE EXCEPTION 'anon table SELECT granted'; END IF;
 IF NOT has_table_privilege('authenticated','partner_profiles_replay_20261123.partner_profiles','SELECT') OR NOT has_table_privilege('authenticated','partner_profiles_replay_20261123.partner_profiles','INSERT') OR NOT has_table_privilege('authenticated','partner_profiles_replay_20261123.partner_profiles','UPDATE') OR NOT has_table_privilege('authenticated','partner_profiles_replay_20261123.partner_profiles','DELETE') THEN RAISE EXCEPTION 'authenticated grants missing'; END IF;
 IF has_function_privilege('anon','partner_profiles_replay_20261123.is_partner_store_public(uuid)','EXECUTE') THEN RAISE EXCEPTION 'anon can call helper predicate'; END IF;
 IF NOT has_function_privilege('anon','partner_profiles_replay_20261123.get_public_partner_guide(text,text,integer,numeric)','EXECUTE') THEN RAISE EXCEPTION 'public RPC grant missing'; END IF;
 SELECT count(*) INTO n FROM pg_policies WHERE schemaname='partner_profiles_replay_20261123' AND tablename='partner_profiles';
 IF n<>2 THEN RAISE EXCEPTION 'Expected member-read/admin-manage RLS policies; got %',n; END IF;
 IF (SELECT count(*) FROM partner_profiles_replay_20261123.get_public_partner_guide(NULL,NULL,NULL,NULL))<>1 THEN RAISE EXCEPTION 'Public RPC did not filter approved/published listing'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='partner_profiles_replay_20261123.partner_profiles'::regclass AND contype='u') OR NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='partner_profiles_replay_20261123.partner_profiles'::regclass AND contype='f') THEN RAISE EXCEPTION 'Unique store key/FK missing'; END IF;
 failed:=false; BEGIN INSERT INTO partner_profiles_replay_20261123.partner_profiles(store_id,category,title,city,min_price,max_price) VALUES('77000000-0000-4000-8000-000000000002','lazer','Bad range','Test',20,10); EXCEPTION WHEN check_violation THEN failed:=true; END;
 IF NOT failed THEN RAISE EXCEPTION 'Price-range invariant failed'; END IF;
 failed:=false; BEGIN INSERT INTO partner_profiles_replay_20261123.partner_profiles(store_id,category,title,city,cover_url) VALUES('77000000-0000-4000-8000-000000000002','invalid','Bad URL','Test','http://example.test'); EXCEPTION WHEN check_violation THEN failed:=true; END;
 IF NOT failed THEN RAISE EXCEPTION 'Category/HTTPS invariant failed'; END IF;
END
$checks$;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='77000000-0000-4000-8000-000000000012';
DO $member$
DECLARE n integer;
BEGIN
 IF (SELECT count(*) FROM partner_profiles_replay_20261123.partner_profiles)<>1 THEN RAISE EXCEPTION 'Member read scope failed'; END IF;
 UPDATE partner_profiles_replay_20261123.partner_profiles SET title='forbidden member edit' WHERE store_id='77000000-0000-4000-8000-000000000001';
 GET DIAGNOSTICS n=ROW_COUNT; IF n<>0 THEN RAISE EXCEPTION 'Member write unexpectedly allowed'; END IF;
END
$member$;
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='77000000-0000-4000-8000-000000000011';
DO $admin$
DECLARE n integer;
BEGIN
 UPDATE partner_profiles_replay_20261123.partner_profiles SET title='admin allowed' WHERE store_id='77000000-0000-4000-8000-000000000001';
 GET DIAGNOSTICS n=ROW_COUNT; IF n<>1 THEN RAISE EXCEPTION 'Approved store admin edit failed'; END IF;
END
$admin$;
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='77000000-0000-4000-8000-000000000013';
DO $pending$
DECLARE n integer;
BEGIN
 UPDATE partner_profiles_replay_20261123.partner_profiles SET title='forbidden pending edit' WHERE store_id='77000000-0000-4000-8000-000000000002';
 GET DIAGNOSTICS n=ROW_COUNT; IF n<>0 THEN RAISE EXCEPTION 'Pending-store admin edit unexpectedly allowed'; END IF;
END
$pending$;
RESET ROLE;
SET LOCAL ROLE anon;
DO $anon$
DECLARE denied boolean:=false;
BEGIN
 BEGIN PERFORM 1 FROM partner_profiles_replay_20261123.partner_profiles;
 EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'anon read base table unexpectedly succeeded'; END IF;
END
$anon$;
RESET ROLE;
ROLLBACK;
