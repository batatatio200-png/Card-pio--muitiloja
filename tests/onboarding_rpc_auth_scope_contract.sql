-- Read-only contract check for onboarding RPC execution grants.
-- Run after supabase/migrations/20261125170000_onboarding_rpc_auth_scope.sql.
DO $$
DECLARE
  v_rpc record;
  v_count integer := 0;
BEGIN
  FOR v_rpc IN
    SELECT p.oid, p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND (
        p.proname IN (
          'request_store',
          'report_store_setup_payment',
          'get_store_setup_payment_info',
          'get_platform_settings',
          'save_platform_settings',
          'get_platform_admin_queue',
          'decide_store_setup_payment'
        )
      )
  LOOP
    v_count := v_count + 1;
    IF has_function_privilege('anon', v_rpc.oid, 'EXECUTE') THEN
      RAISE EXCEPTION 'Anonymous execution still granted: %(%)', v_rpc.proname, v_rpc.args;
    END IF;
    IF NOT has_function_privilege('authenticated', v_rpc.oid, 'EXECUTE') THEN
      RAISE EXCEPTION 'Authenticated execution missing: %(%)', v_rpc.proname, v_rpc.args;
    END IF;
  END LOOP;

  IF v_count <> 9 THEN
    RAISE EXCEPTION 'Expected 9 onboarding RPC signatures, found %', v_count;
  END IF;
END;
$$;
