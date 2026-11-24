-- Run only in the isolated Supabase TEST project after draft 091 is installed.
-- The unique synthetic fingerprint and all DDL/DML are rolled back at the end.
BEGIN;
DO $$
DECLARE
  v_fingerprint text := replace(gen_random_uuid()::text, '-', '') || repeat('a', 32);
  v_decision jsonb;
  v_n integer;
BEGIN
  IF to_regprocedure('public.booking_public_ip_rate_limit(text)') IS NULL
     OR to_regprocedure('public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text)') IS NULL
     OR to_regprocedure('public.booking_public_request_stay(text,uuid,uuid,date,date,integer,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'Draft rate limiter or booking write RPC is missing.';
  END IF;

  FOR v_n IN 1..13 LOOP
    v_decision := public.booking_public_ip_rate_limit(v_fingerprint);
    IF (v_decision->>'allowed')::boolean IS DISTINCT FROM (v_n <= 12) THEN
      RAISE EXCEPTION 'Unexpected decision on attempt %: %', v_n, v_decision;
    END IF;
  END LOOP;

  IF has_function_privilege('anon', to_regprocedure('public.booking_public_ip_rate_limit(text)'), 'EXECUTE')
     OR has_function_privilege('authenticated', to_regprocedure('public.booking_public_ip_rate_limit(text)'), 'EXECUTE') THEN
    RAISE EXCEPTION 'Browser role can execute the IP limiter.';
  END IF;
  IF NOT has_function_privilege('service_role', to_regprocedure('public.booking_public_ip_rate_limit(text)'), 'EXECUTE') THEN
    RAISE EXCEPTION 'Server role cannot execute the IP limiter.';
  END IF;

  IF has_function_privilege('anon', to_regprocedure('public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text)'), 'EXECUTE')
     OR has_function_privilege('authenticated', to_regprocedure('public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text)'), 'EXECUTE')
     OR has_function_privilege('anon', to_regprocedure('public.booking_public_request_stay(text,uuid,uuid,date,date,integer,text,text,text,text)'), 'EXECUTE')
     OR has_function_privilege('authenticated', to_regprocedure('public.booking_public_request_stay(text,uuid,uuid,date,date,integer,text,text,text,text)'), 'EXECUTE') THEN
    RAISE EXCEPTION 'A public booking write RPC is still executable by browser roles.';
  END IF;
  IF NOT has_function_privilege('service_role', to_regprocedure('public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text)'), 'EXECUTE')
     OR NOT has_function_privilege('service_role', to_regprocedure('public.booking_public_request_stay(text,uuid,uuid,date,date,integer,text,text,text,text)'), 'EXECUTE') THEN
    RAISE EXCEPTION 'The server role is missing execute privilege on a booking write RPC.';
  END IF;
END;
$$;
ROLLBACK;
