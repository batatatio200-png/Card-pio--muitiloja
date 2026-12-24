-- TEST ONLY. Applies the feature migration and synthetic fixtures in one transaction,
-- exercises token validation / dedupe / cooldown / grants, and rolls all changes back.
-- Never run against production.
BEGIN;
\ir ../supabase/migrations/20261224100000_service_session_waiter_calls.sql
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
VALUES ('92400000-0000-0000-0000-000000000001','authenticated','authenticated','session-call-owner@example.invalid','',now(),'{}','{}',now(),now());
INSERT INTO public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published,delivery_enabled,pickup_enabled,table_service_enabled)
VALUES ('92400000-0000-0000-0000-000000000011','Standalone waiter call QA','session-call-924','92400000-0000-0000-0000-000000000001','approved','catalog',true,true,false,true);
INSERT INTO public.waiter_service_sessions(id,store_id,public_token,customer_name,location_reference,created_by_user_id,created_by_name,status,expires_at)
VALUES ('92400000-0000-0000-0000-000000000012','92400000-0000-0000-0000-000000000011','9240000a-0000-0000-0000-000000000012','Cliente QA','Ponto de teste','92400000-0000-0000-0000-000000000001','Equipe QA','open',now()+interval '1 hour');
DO $test$
BEGIN
 IF pg_catalog.has_table_privilege('anon','public.store_service_session_waiter_calls','SELECT') OR pg_catalog.has_table_privilege('authenticated','public.store_service_session_waiter_calls','INSERT') THEN RAISE EXCEPTION 'FAIL direct table access granted'; END IF;
 IF NOT pg_catalog.has_function_privilege('anon','public.request_service_session_waiter_call(text,uuid)','EXECUTE') OR NOT pg_catalog.has_function_privilege('anon','public.get_public_service_session_waiter_call_status(text,uuid)','EXECUTE') THEN RAISE EXCEPTION 'FAIL public RPC grants missing'; END IF;
 IF pg_catalog.has_function_privilege('anon','public.list_store_service_session_waiter_calls(uuid)','EXECUTE') THEN RAISE EXCEPTION 'FAIL anonymous staff listing access'; END IF;
 IF NOT pg_catalog.has_function_privilege('authenticated','public.list_store_service_session_waiter_calls(uuid)','EXECUTE') OR NOT pg_catalog.has_function_privilege('anon','public.waiter_guest_resolve_service_session_waiter_call(text,text,uuid)','EXECUTE') THEN RAISE EXCEPTION 'FAIL staff RPC grants missing'; END IF;
END;
$test$;
SET LOCAL ROLE anon;
DO $test$
DECLARE a jsonb; b jsonb; state jsonb;
BEGIN
 a:=public.request_service_session_waiter_call('session-call-924','9240000a-0000-0000-0000-000000000012');
 b:=public.request_service_session_waiter_call('session-call-924','9240000a-0000-0000-0000-000000000012');
 state:=public.get_public_service_session_waiter_call_status('session-call-924','9240000a-0000-0000-0000-000000000012');
 IF a->>'accepted'<>'true' OR b->>'already_pending'<>'true' OR state->>'valid'<>'true' OR state->>'pending'<>'true' THEN RAISE EXCEPTION 'FAIL valid session token or one-pending dedupe'; END IF;
 state:=public.get_public_service_session_waiter_call_status('session-call-924','9240000b-0000-0000-0000-000000000099');
 IF state->>'valid'<>'false' OR state->>'pending'<>'false' THEN RAISE EXCEPTION 'FAIL invalid session token accepted'; END IF;
 BEGIN PERFORM public.request_service_session_waiter_call('session-call-924','9240000b-0000-0000-0000-000000000099'); RAISE EXCEPTION 'FAIL invalid session token created call'; EXCEPTION WHEN OTHERS THEN IF sqlerrm NOT LIKE 'Comanda inválida%' THEN RAISE; END IF; END;
END;
$test$;
RESET ROLE;
UPDATE public.store_service_session_waiter_calls SET resolved_at=now() WHERE store_id='92400000-0000-0000-0000-000000000011';
SET LOCAL ROLE anon;
DO $test$
DECLARE result jsonb;
BEGIN
 result:=public.request_service_session_waiter_call('session-call-924','9240000a-0000-0000-0000-000000000012');
 IF result->>'accepted'<>'false' OR coalesce((result->>'cooldown_seconds')::int,0)<1 THEN RAISE EXCEPTION 'FAIL 30-second cooldown not enforced'; END IF;
END;
$test$;
RESET ROLE;
ROLLBACK;
