-- Read-only contract: internal secure TV RPCs are service_role-only.
DO $$
DECLARE
  v_name text;
  v_args text;
  v_oid regprocedure;
  v_count integer := 0;
BEGIN
  FOR v_name, v_args IN
    SELECT * FROM (VALUES
      ('tv_device_auth_rate_limit', 'text'),
      ('create_tv_terminal_pairing_request_secure', 'text,text,text'),
      ('tv_device_authenticate', 'uuid,text')
    ) AS expected(name,args)
  LOOP
    v_oid := to_regprocedure(format('public.%I(%s)', v_name, v_args));
    IF v_oid IS NULL THEN RAISE EXCEPTION 'Missing TV auth RPC: %(%)', v_name, v_args; END IF;
    v_count := v_count + 1;
    IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN RAISE EXCEPTION 'anon can execute %(%)', v_name, v_args; END IF;
    IF has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN RAISE EXCEPTION 'authenticated can execute service-only RPC %(%)', v_name, v_args; END IF;
    IF NOT has_function_privilege('service_role', v_oid, 'EXECUTE') THEN RAISE EXCEPTION 'service_role cannot execute %(%)', v_name, v_args; END IF;
  END LOOP;
  IF v_count <> 3 THEN RAISE EXCEPTION 'Expected three TV auth RPC checks'; END IF;
END;
$$;
