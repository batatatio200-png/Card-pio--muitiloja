-- Separate, session-scoped customer calls. The existing public_token is the
-- bearer credential; it is validated on every public request/status call.
CREATE TABLE IF NOT EXISTS public.store_service_session_waiter_calls (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  service_session_id uuid NOT NULL REFERENCES public.waiter_service_sessions(id) ON DELETE CASCADE,
  customer_name text NOT NULL,
  reference text,
  requested_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz,
  resolved_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  resolved_guest_waiter_id uuid REFERENCES public.store_guest_waiters(id) ON DELETE SET NULL,
  resolved_by_display_name text,
  CONSTRAINT service_session_waiter_calls_single_resolver CHECK (resolved_by IS NULL OR resolved_guest_waiter_id IS NULL)
);
CREATE INDEX IF NOT EXISTS service_session_waiter_calls_pending_idx
  ON public.store_service_session_waiter_calls(store_id,requested_at) WHERE resolved_at IS NULL;
CREATE INDEX IF NOT EXISTS service_session_waiter_calls_history_idx
  ON public.store_service_session_waiter_calls(store_id,service_session_id,requested_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS service_session_waiter_calls_one_pending_idx
  ON public.store_service_session_waiter_calls(store_id,service_session_id) WHERE resolved_at IS NULL;
ALTER TABLE public.store_service_session_waiter_calls ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_service_session_waiter_calls FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.request_service_session_waiter_call(p_store_slug text,p_session_token uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_store_id uuid; v_session public.waiter_service_sessions%rowtype; v_last timestamptz; v_id uuid;
BEGIN
 SELECT s.id INTO v_store_id FROM public.stores s WHERE s.slug=lower(trim(coalesce(p_store_slug,''))) AND s.approval_status='approved' AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE;
 SELECT ss.* INTO v_session FROM public.waiter_service_sessions ss WHERE ss.store_id=v_store_id AND ss.public_token=p_session_token AND ss.status='open' AND ss.expires_at>now();
 IF v_session.id IS NULL THEN RAISE EXCEPTION 'Comanda inválida ou encerrada.'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store_id::text||':'||v_session.id::text,0));
 IF EXISTS(SELECT 1 FROM public.store_service_session_waiter_calls c WHERE c.store_id=v_store_id AND c.service_session_id=v_session.id AND c.resolved_at IS NULL)
 THEN RETURN jsonb_build_object('accepted',true,'already_pending',true); END IF;
 SELECT max(requested_at) INTO v_last FROM public.store_service_session_waiter_calls WHERE store_id=v_store_id AND service_session_id=v_session.id;
 IF v_last IS NOT NULL AND v_last>now()-interval '30 seconds' THEN
  RETURN jsonb_build_object('accepted',false,'cooldown_seconds',greatest(1,ceil(30-extract(epoch FROM(now()-v_last)))::integer));
 END IF;
 INSERT INTO public.store_service_session_waiter_calls(store_id,service_session_id,customer_name,reference)
 VALUES(v_store_id,v_session.id,v_session.customer_name,v_session.location_reference) RETURNING id INTO v_id;
 RETURN jsonb_build_object('accepted',true,'already_pending',false);
END;$f$;

CREATE OR REPLACE FUNCTION public.get_public_service_session_waiter_call_status(p_store_slug text,p_session_token uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_store_id uuid; v_session_id uuid;
BEGIN
 SELECT s.id,ss.id INTO v_store_id,v_session_id FROM public.stores s JOIN public.waiter_service_sessions ss ON ss.store_id=s.id
 WHERE s.slug=lower(trim(coalesce(p_store_slug,''))) AND s.approval_status='approved' AND s.is_published IS TRUE
 AND s.table_service_enabled IS TRUE AND ss.public_token=p_session_token AND ss.status='open' AND ss.expires_at>now();
 IF v_session_id IS NULL THEN RETURN jsonb_build_object('valid',false,'pending',false); END IF;
 RETURN jsonb_build_object('valid',true,'pending',EXISTS(SELECT 1 FROM public.store_service_session_waiter_calls c
 WHERE c.store_id=v_store_id AND c.service_session_id=v_session_id AND c.resolved_at IS NULL));
END;$f$;

CREATE OR REPLACE FUNCTION public.list_store_service_session_waiter_calls(p_store_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $f$
BEGIN
 IF auth.uid() IS NULL OR NOT (public.is_store_admin(p_store_id) OR EXISTS(SELECT 1 FROM public.store_members m WHERE m.store_id=p_store_id AND m.user_id=auth.uid() AND m.role IN ('cashier','waiter') AND (m.role<>'waiter' OR EXISTS(SELECT 1 FROM public.store_waiter_profiles p WHERE p.store_id=m.store_id AND p.user_id=m.user_id AND p.active)))) THEN RAISE EXCEPTION 'Acesso restrito à equipe autorizada desta loja.'; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'service_session_id',c.service_session_id,'customer_name',c.customer_name,'reference',c.reference,'requested_at',c.requested_at) ORDER BY c.requested_at ASC) FROM (SELECT * FROM public.store_service_session_waiter_calls WHERE store_id=p_store_id AND resolved_at IS NULL ORDER BY requested_at ASC LIMIT 50)c),'[]'::jsonb);
END;$f$;
CREATE OR REPLACE FUNCTION public.resolve_store_service_session_waiter_call(p_store_id uuid,p_call_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_name text;
BEGIN
 IF auth.uid() IS NULL OR NOT (public.is_store_admin(p_store_id) OR EXISTS(SELECT 1 FROM public.store_members m WHERE m.store_id=p_store_id AND m.user_id=auth.uid() AND m.role IN ('cashier','waiter') AND (m.role<>'waiter' OR EXISTS(SELECT 1 FROM public.store_waiter_profiles p WHERE p.store_id=m.store_id AND p.user_id=m.user_id AND p.active)))) THEN RAISE EXCEPTION 'Acesso restrito à equipe autorizada desta loja.'; END IF;
 SELECT coalesce(p.display_name,u.email,'Equipe') INTO v_name FROM auth.users u LEFT JOIN public.store_waiter_profiles p ON p.user_id=u.id AND p.store_id=p_store_id AND p.active WHERE u.id=auth.uid();
 UPDATE public.store_service_session_waiter_calls SET resolved_at=now(),resolved_by=auth.uid(),resolved_guest_waiter_id=NULL,resolved_by_display_name=coalesce(v_name,'Equipe') WHERE id=p_call_id AND store_id=p_store_id AND resolved_at IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Chamado já atendido ou não encontrado nesta loja.'; END IF; RETURN jsonb_build_object('resolved',true);
END;$f$;
CREATE OR REPLACE FUNCTION public.waiter_guest_list_service_session_waiter_calls(p_store_slug text,p_token text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_store_id uuid;v_waiter_id uuid;
BEGIN
 SELECT s.id,w.id INTO v_store_id,v_waiter_id FROM public.stores s JOIN public.store_guest_waiters w ON w.store_id=s.id WHERE s.slug=lower(trim(coalesce(p_store_slug,''))) AND s.approval_status='approved' AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE AND w.token_hash=extensions.digest(coalesce(p_token,''),'sha256') AND w.revoked_at IS NULL LIMIT 1;
 IF v_waiter_id IS NULL THEN RAISE EXCEPTION 'Link do garçom removido ou inválido.'; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'service_session_id',c.service_session_id,'customer_name',c.customer_name,'reference',c.reference,'requested_at',c.requested_at) ORDER BY c.requested_at ASC) FROM (SELECT * FROM public.store_service_session_waiter_calls WHERE store_id=v_store_id AND resolved_at IS NULL ORDER BY requested_at ASC LIMIT 50)c),'[]'::jsonb);
END;$f$;
CREATE OR REPLACE FUNCTION public.waiter_guest_resolve_service_session_waiter_call(p_store_slug text,p_token text,p_call_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
DECLARE v_store_id uuid;v_waiter_id uuid;v_name text;
BEGIN
 SELECT s.id,w.id,w.display_name INTO v_store_id,v_waiter_id,v_name FROM public.stores s JOIN public.store_guest_waiters w ON w.store_id=s.id WHERE s.slug=lower(trim(coalesce(p_store_slug,''))) AND s.approval_status='approved' AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE AND w.token_hash=extensions.digest(coalesce(p_token,''),'sha256') AND w.revoked_at IS NULL LIMIT 1;
 IF v_waiter_id IS NULL THEN RAISE EXCEPTION 'Link do garçom removido ou inválido.'; END IF;
 UPDATE public.store_service_session_waiter_calls SET resolved_at=now(),resolved_by=NULL,resolved_guest_waiter_id=v_waiter_id,resolved_by_display_name=v_name WHERE id=p_call_id AND store_id=v_store_id AND resolved_at IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Chamado já atendido ou não encontrado nesta loja.'; END IF; RETURN jsonb_build_object('resolved',true);
END;$f$;

REVOKE ALL ON FUNCTION public.request_service_session_waiter_call(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_service_session_waiter_call(text,uuid) TO anon,authenticated;
REVOKE ALL ON FUNCTION public.get_public_service_session_waiter_call_status(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_service_session_waiter_call_status(text,uuid) TO anon,authenticated;
REVOKE ALL ON FUNCTION public.list_store_service_session_waiter_calls(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.list_store_service_session_waiter_calls(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.resolve_store_service_session_waiter_call(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.resolve_store_service_session_waiter_call(uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.waiter_guest_list_service_session_waiter_calls(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.waiter_guest_list_service_session_waiter_calls(text,text) TO anon,authenticated;
REVOKE ALL ON FUNCTION public.waiter_guest_resolve_service_session_waiter_call(text,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.waiter_guest_resolve_service_session_waiter_call(text,text,uuid) TO anon,authenticated;



CREATE OR REPLACE FUNCTION public.clear_service_session_waiter_call_on_close()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
BEGIN
 IF OLD.status='open' AND NEW.status<>'open' THEN
  UPDATE public.store_service_session_waiter_calls SET resolved_at=now(),resolved_by_display_name='Comanda encerrada'
  WHERE store_id=NEW.store_id AND service_session_id=NEW.id AND resolved_at IS NULL;
 END IF;
 RETURN NEW;
END;$f$;
REVOKE ALL ON FUNCTION public.clear_service_session_waiter_call_on_close() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS clear_service_session_waiter_call_after_close ON public.waiter_service_sessions;
CREATE TRIGGER clear_service_session_waiter_call_after_close AFTER UPDATE OF status ON public.waiter_service_sessions
FOR EACH ROW EXECUTE FUNCTION public.clear_service_session_waiter_call_on_close();
