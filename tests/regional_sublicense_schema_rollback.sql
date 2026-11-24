-- Read-only schema/ACL contract; safe to run against isolated TEST inside transaction.
-- No fake auth users, grants, packages, stores, or payments are inserted.
BEGIN;
DO $$
DECLARE v_oid oid;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='regional_master_grants' AND column_name='parent_grant_id'
  ) THEN RAISE EXCEPTION 'parent_grant_id column is missing'; END IF;

  FOREACH v_oid IN ARRAY ARRAY[
    to_regprocedure('public.client_list_partner_store_grants()'),
    to_regprocedure('public.client_create_partner_store_grant(uuid,text,integer)'),
    to_regprocedure('public.client_confirm_partner_store_payment(uuid)'),
    to_regprocedure('public.client_set_partner_store_grant_status(uuid,text)'),
    to_regprocedure('public.regional_master_create_store(uuid,text,text,text,double precision,double precision)')
  ] LOOP
    IF v_oid IS NULL THEN RAISE EXCEPTION 'Required sublicensing RPC is missing'; END IF;
    IF NOT has_function_privilege('authenticated',v_oid,'EXECUTE') THEN
      RAISE EXCEPTION 'Authenticated role cannot execute expected scoped RPC %',v_oid::regprocedure;
    END IF;
    IF has_function_privilege('anon',v_oid,'EXECUTE') THEN
      RAISE EXCEPTION 'Anonymous role must not execute scoped RPC %',v_oid::regprocedure;
    END IF;
  END LOOP;

  IF has_table_privilege('authenticated','public.regional_master_grants','INSERT,UPDATE,DELETE') THEN
    RAISE EXCEPTION 'Authenticated role has direct write privileges on regional grants';
  END IF;
  IF has_table_privilege('authenticated','public.regional_store_licenses','INSERT,UPDATE,DELETE') THEN
    RAISE EXCEPTION 'Authenticated role has direct write privileges on store licenses';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.regional_master_grants'::regclass) THEN
    RAISE EXCEPTION 'Regional grants table must retain RLS';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='regional_grant_audit_no_mutation' AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'Append-only audit guard is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='cascade_regional_parent_status' AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'Parent status cascade is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class WHERE oid='regional_private.store_create_contexts'::regclass AND relrowsecurity) THEN
    RAISE EXCEPTION 'Private store-create context table or RLS is missing';
  END IF;
  IF has_schema_privilege('authenticated','regional_private','USAGE,CREATE')
     OR has_table_privilege('authenticated','regional_private.store_create_contexts','SELECT,INSERT,UPDATE,DELETE') THEN
    RAISE EXCEPTION 'Authenticated role can access the private store-create authorization context';
  END IF;
  IF has_function_privilege('authenticated','public.guard_regional_store_insert()','EXECUTE')
     OR has_function_privilege('anon','public.guard_regional_store_insert()','EXECUTE') THEN
    RAISE EXCEPTION 'Trigger-only regional store guard is directly executable';
  END IF;
END;
$$;
ROLLBACK;
