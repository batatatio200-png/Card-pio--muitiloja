-- TEST ONLY: applies both drafts, creates synthetic fixtures, exercises QR-token security and rolls the transaction back.
-- Paste this complete file only in Supabase TEST SQL Editor. Never run in production.
begin;

-- Customer QR calls for a waiter. Public requests are table-scoped, deduplicated,
-- and rate-limited; only authorized store staff can list/resolve them.
CREATE TABLE IF NOT EXISTS public.store_table_waiter_calls (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  table_id uuid NOT NULL REFERENCES public.store_tables(id) ON DELETE CASCADE,
  table_number integer NOT NULL CHECK (table_number BETWEEN 1 AND 20),
  requested_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz,
  resolved_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  resolved_guest_waiter_id uuid REFERENCES public.store_guest_waiters(id) ON DELETE SET NULL,
  resolved_by_display_name text,
  CONSTRAINT store_table_waiter_calls_single_resolver CHECK (resolved_by IS NULL OR resolved_guest_waiter_id IS NULL)
);
CREATE INDEX IF NOT EXISTS store_table_waiter_calls_pending_store_idx
  ON public.store_table_waiter_calls(store_id, requested_at)
  WHERE resolved_at IS NULL;
CREATE INDEX IF NOT EXISTS store_table_waiter_calls_table_history_idx
  ON public.store_table_waiter_calls(store_id, table_id, requested_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS store_table_waiter_calls_one_pending_per_table_idx
  ON public.store_table_waiter_calls(store_id, table_id)
  WHERE resolved_at IS NULL;
ALTER TABLE public.store_table_waiter_calls ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_table_waiter_calls FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.request_table_waiter_call(p_store_slug text, p_table_number integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE
  v_store public.stores%rowtype;
  v_table public.store_tables%rowtype;
  v_pending public.store_table_waiter_calls%rowtype;
  v_last_requested timestamptz;
  v_call_id uuid;
BEGIN
  IF p_table_number IS NULL OR p_table_number NOT BETWEEN 1 AND 20 THEN
    RAISE EXCEPTION 'Mesa inválida.';
  END IF;
  SELECT * INTO v_store FROM public.stores
   WHERE slug=lower(trim(coalesce(p_store_slug,'')))
     AND approval_status='approved' AND is_published IS TRUE AND table_service_enabled IS TRUE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cardápio indisponível para chamado de garçom.'; END IF;
  SELECT * INTO v_table FROM public.store_tables
   WHERE store_id=v_store.id AND table_number=p_table_number AND is_active IS TRUE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Mesa ativa não encontrada.'; END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_store.id::text||':'||v_table.id::text, 0)
  );
  SELECT * INTO v_pending FROM public.store_table_waiter_calls
   WHERE store_id=v_store.id AND table_id=v_table.id AND resolved_at IS NULL
   ORDER BY requested_at DESC LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object('accepted',true,'already_pending',true,'table_number',v_table.table_number);
  END IF;
  SELECT max(requested_at) INTO v_last_requested FROM public.store_table_waiter_calls
   WHERE store_id=v_store.id AND table_id=v_table.id;
  IF v_last_requested IS NOT NULL AND v_last_requested>now()-interval '30 seconds' THEN
    RETURN jsonb_build_object(
      'accepted',false,'cooldown_seconds',greatest(1,ceil(30-extract(epoch FROM (now()-v_last_requested)))::integer),
      'table_number',v_table.table_number
    );
  END IF;
  INSERT INTO public.store_table_waiter_calls(store_id,table_id,table_number)
  VALUES(v_store.id,v_table.id,v_table.table_number) RETURNING id INTO v_call_id;
  RETURN jsonb_build_object('accepted',true,'already_pending',false,'call_id',v_call_id,'table_number',v_table.table_number);
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_table_waiter_call_status(p_store_slug text, p_table_number integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid; v_table_id uuid;
BEGIN
  IF p_table_number IS NULL OR p_table_number NOT BETWEEN 1 AND 20 THEN
    RETURN jsonb_build_object('pending',false);
  END IF;
  SELECT s.id,t.id INTO v_store_id,v_table_id
  FROM public.stores s JOIN public.store_tables t ON t.store_id=s.id
  WHERE s.slug=lower(trim(coalesce(p_store_slug,''))) AND s.approval_status='approved'
    AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE
    AND t.table_number=p_table_number AND t.is_active IS TRUE;
  IF v_table_id IS NULL THEN RETURN jsonb_build_object('pending',false); END IF;
  RETURN jsonb_build_object('pending',EXISTS(
    SELECT 1 FROM public.store_table_waiter_calls c
    WHERE c.store_id=v_store_id AND c.table_id=v_table_id AND c.resolved_at IS NULL
  ));
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_store_table_waiter_calls(p_store_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT (
    public.is_store_admin(p_store_id) OR EXISTS(
      SELECT 1 FROM public.store_members m
      WHERE m.store_id=p_store_id AND m.user_id=auth.uid()
        AND m.role IN ('cashier','waiter')
        AND (m.role<>'waiter' OR EXISTS(
          SELECT 1 FROM public.store_waiter_profiles p
          WHERE p.store_id=m.store_id AND p.user_id=m.user_id AND p.active
        ))
    )
  ) THEN RAISE EXCEPTION 'Acesso restrito à equipe autorizada desta loja.'; END IF;
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object('id',c.id,'table_id',c.table_id,'table_number',c.table_number,'requested_at',c.requested_at)
                    ORDER BY c.requested_at ASC)
    FROM (SELECT * FROM public.store_table_waiter_calls
          WHERE store_id=p_store_id AND resolved_at IS NULL
          ORDER BY requested_at ASC LIMIT 50) c
  ),'[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.resolve_store_table_waiter_call(p_store_id uuid, p_call_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_name text;
BEGIN
  IF auth.uid() IS NULL OR NOT (
    public.is_store_admin(p_store_id) OR EXISTS(
      SELECT 1 FROM public.store_members m
      WHERE m.store_id=p_store_id AND m.user_id=auth.uid()
        AND m.role IN ('cashier','waiter')
        AND (m.role<>'waiter' OR EXISTS(
          SELECT 1 FROM public.store_waiter_profiles p
          WHERE p.store_id=m.store_id AND p.user_id=m.user_id AND p.active
        ))
    )
  ) THEN RAISE EXCEPTION 'Acesso restrito à equipe autorizada desta loja.'; END IF;
  SELECT coalesce(p.display_name,u.email,'Equipe') INTO v_name
  FROM auth.users u LEFT JOIN public.store_waiter_profiles p
    ON p.user_id=u.id AND p.store_id=p_store_id AND p.active
  WHERE u.id=auth.uid();
  UPDATE public.store_table_waiter_calls SET resolved_at=now(),resolved_by=auth.uid(),
    resolved_guest_waiter_id=NULL,resolved_by_display_name=coalesce(v_name,'Equipe')
  WHERE id=p_call_id AND store_id=p_store_id AND resolved_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Chamado já atendido ou não encontrado nesta loja.'; END IF;
  RETURN jsonb_build_object('resolved',true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.waiter_guest_list_table_waiter_calls(p_store_slug text, p_token text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid; v_waiter_id uuid;
BEGIN
  SELECT s.id,w.id INTO v_store_id,v_waiter_id
  FROM public.stores s JOIN public.store_guest_waiters w ON w.store_id=s.id
  WHERE s.slug=lower(trim(coalesce(p_store_slug,''))) AND s.approval_status='approved'
    AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE
    AND w.token_hash=extensions.digest(coalesce(p_token,''),'sha256') AND w.revoked_at IS NULL
  LIMIT 1;
  IF v_waiter_id IS NULL THEN RAISE EXCEPTION 'Link do garçom removido ou inválido.'; END IF;
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object('id',c.id,'table_id',c.table_id,'table_number',c.table_number,'requested_at',c.requested_at)
                    ORDER BY c.requested_at ASC)
    FROM (SELECT * FROM public.store_table_waiter_calls
          WHERE store_id=v_store_id AND resolved_at IS NULL
          ORDER BY requested_at ASC LIMIT 50) c
  ),'[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.waiter_guest_resolve_table_waiter_call(p_store_slug text, p_token text, p_call_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid; v_waiter_id uuid; v_waiter_name text;
BEGIN
  SELECT s.id,w.id,w.display_name INTO v_store_id,v_waiter_id,v_waiter_name
  FROM public.stores s JOIN public.store_guest_waiters w ON w.store_id=s.id
  WHERE s.slug=lower(trim(coalesce(p_store_slug,''))) AND s.approval_status='approved'
    AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE
    AND w.token_hash=extensions.digest(coalesce(p_token,''),'sha256') AND w.revoked_at IS NULL
  LIMIT 1;
  IF v_waiter_id IS NULL THEN RAISE EXCEPTION 'Link do garçom removido ou inválido.'; END IF;
  UPDATE public.store_table_waiter_calls SET resolved_at=now(),resolved_by=NULL,
    resolved_guest_waiter_id=v_waiter_id,resolved_by_display_name=v_waiter_name
  WHERE id=p_call_id AND store_id=v_store_id AND resolved_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Chamado já atendido ou não encontrado nesta loja.'; END IF;
  RETURN jsonb_build_object('resolved',true);
END;
$function$;

-- Once an occupied table is actually released, retire its old call so it
-- cannot be mistaken for a request from the next customer.
CREATE OR REPLACE FUNCTION public.clear_table_waiter_call_on_release()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
BEGIN
  IF OLD.status='occupied' AND NEW.status='available' THEN
    UPDATE public.store_table_waiter_calls
       SET resolved_at=now(), resolved_by_display_name='Mesa liberada'
     WHERE store_id=NEW.store_id AND table_id=NEW.id AND resolved_at IS NULL;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.clear_table_waiter_call_on_release() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS clear_waiter_call_after_table_release ON public.store_tables;
CREATE TRIGGER clear_waiter_call_after_table_release
AFTER UPDATE OF status ON public.store_tables
FOR EACH ROW EXECUTE FUNCTION public.clear_table_waiter_call_on_release();

-- Optional Web Push for direct-link waiters who already opted in. The in-panel
-- list remains the source of truth if push is unavailable or not configured.
CREATE OR REPLACE FUNCTION public.dispatch_table_waiter_call_push()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_secret text; v_slug text; v_sub record;
BEGIN
  BEGIN
    SELECT decrypted_secret INTO v_secret FROM vault.decrypted_secrets WHERE name='netlify_push_webhook' LIMIT 1;
    IF coalesce(v_secret,'')='' THEN RETURN NEW; END IF;
    SELECT slug INTO v_slug FROM public.stores WHERE id=NEW.store_id;
    FOR v_sub IN
      SELECT sub.subscription
      FROM public.waiter_guest_push_subscriptions sub
      JOIN public.store_guest_waiters w ON w.id=sub.waiter_id AND w.store_id=sub.store_id AND w.revoked_at IS NULL
      WHERE sub.store_id=NEW.store_id
    LOOP
      PERFORM net.http_post(
        url:='https://tio-batata-cardapio.netlify.app/.netlify/functions/push-order',
        headers:=jsonb_build_object('content-type','application/json','authorization','Bearer '||v_secret),
        body:=jsonb_build_object('subscription',v_sub.subscription,'notification',jsonb_build_object(
          'title','Chamado na Mesa '||NEW.table_number,
          'body','Um cliente pediu a presença do garçom.',
          'url','/waiter.html?loja='||v_slug,
          'tag','waiter-table-call-'||NEW.id,
          'icon','/pwa-icon-192.png')),
        timeout_milliseconds:=10000
      );
    END LOOP;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'Web Push do chamado da mesa falhou; chamado permaneceu registrado.';
  END;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.dispatch_table_waiter_call_push() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS store_table_waiter_call_push ON public.store_table_waiter_calls;
CREATE TRIGGER store_table_waiter_call_push
AFTER INSERT ON public.store_table_waiter_calls
FOR EACH ROW EXECUTE FUNCTION public.dispatch_table_waiter_call_push();

REVOKE ALL ON FUNCTION public.request_table_waiter_call(text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_table_waiter_call(text,integer) TO anon,authenticated;
REVOKE ALL ON FUNCTION public.get_public_table_waiter_call_status(text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_table_waiter_call_status(text,integer) TO anon,authenticated;
REVOKE ALL ON FUNCTION public.list_store_table_waiter_calls(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.list_store_table_waiter_calls(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.resolve_store_table_waiter_call(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.resolve_store_table_waiter_call(uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.waiter_guest_list_table_waiter_calls(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.waiter_guest_list_table_waiter_calls(text,text) TO anon,authenticated;
REVOKE ALL ON FUNCTION public.waiter_guest_resolve_table_waiter_call(text,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.waiter_guest_resolve_table_waiter_call(text,text,uuid) TO anon,authenticated;


-- Per-table bearer tokens for waiter-call QR codes. Raw tokens are kept only in this
-- RLS-protected table so authorized staff can reprint stable QR URLs. Public clients
-- can neither read the table nor request a waiter without the matching token.
CREATE TABLE IF NOT EXISTS public.store_table_call_qr_tokens (
  table_id uuid PRIMARY KEY,
  store_id uuid NOT NULL,
  token text NOT NULL UNIQUE CHECK (token ~ '^[0-9a-f]{64}$'),
  token_hash bytea NOT NULL UNIQUE CHECK (octet_length(token_hash)=32),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT store_table_call_qr_tokens_table_fk
    FOREIGN KEY (store_id,table_id)
    REFERENCES public.store_tables(store_id,id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS store_table_call_qr_tokens_store_idx
  ON public.store_table_call_qr_tokens(store_id,table_id);
ALTER TABLE public.store_table_call_qr_tokens ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_table_call_qr_tokens FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.ensure_store_table_call_qr_token(p_store_id uuid,p_table_id uuid)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_token text;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.store_tables t JOIN public.stores s ON s.id=t.store_id
    WHERE t.id=p_table_id AND t.store_id=p_store_id AND t.is_active IS TRUE
      AND s.approval_status='approved' AND s.table_service_enabled IS TRUE
  ) THEN RAISE EXCEPTION 'Mesa ativa indisponível para gerar QR.'; END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_store_id::text||':'||p_table_id::text,0)
  );
  SELECT token INTO v_token FROM public.store_table_call_qr_tokens
   WHERE store_id=p_store_id AND table_id=p_table_id;
  IF FOUND THEN RETURN v_token; END IF;
  v_token:=encode(extensions.gen_random_bytes(32),'hex');
  INSERT INTO public.store_table_call_qr_tokens(store_id,table_id,token,token_hash)
  VALUES(p_store_id,p_table_id,v_token,extensions.digest(v_token,'sha256'));
  RETURN v_token;
END;
$function$;
REVOKE ALL ON FUNCTION public.ensure_store_table_call_qr_token(uuid,uuid) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.get_store_table_call_qr_tokens(p_store_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE r record; v_token text; v_result jsonb:='[]'::jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT (
    public.is_store_admin(p_store_id) OR EXISTS(
      SELECT 1 FROM public.store_members m
      WHERE m.store_id=p_store_id AND m.user_id=auth.uid() AND m.role='cashier'
    )
  ) THEN RAISE EXCEPTION 'Acesso restrito ao responsável/caixa desta loja.'; END IF;
  FOR r IN SELECT id,table_number FROM public.store_tables
           WHERE store_id=p_store_id AND is_active IS TRUE ORDER BY table_number
  LOOP
    v_token:=public.ensure_store_table_call_qr_token(p_store_id,r.id);
    v_result:=v_result||jsonb_build_array(jsonb_build_object(
      'table_id',r.id,'table_number',r.table_number,'token',v_token
    ));
  END LOOP;
  RETURN v_result;
END;
$function$;
REVOKE ALL ON FUNCTION public.get_store_table_call_qr_tokens(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_store_table_call_qr_tokens(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.waiter_account_table_call_qr_token(p_store_slug text,p_table_id uuid)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre no painel do garçom.'; END IF;
  SELECT s.id INTO v_store_id
  FROM public.stores s JOIN public.store_members m ON m.store_id=s.id
  JOIN public.store_waiter_profiles p ON p.store_id=m.store_id AND p.user_id=m.user_id AND p.active
  WHERE s.slug=lower(trim(coalesce(p_store_slug,''))) AND s.approval_status='approved'
    AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE
    AND m.user_id=auth.uid() AND m.role='waiter';
  IF v_store_id IS NULL THEN RAISE EXCEPTION 'Acesso de garçom inválido para esta loja.'; END IF;
  RETURN public.ensure_store_table_call_qr_token(v_store_id,p_table_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.waiter_account_table_call_qr_token(text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.waiter_account_table_call_qr_token(text,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.waiter_guest_table_call_qr_token(p_store_slug text,p_token text,p_table_id uuid)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid; v_waiter_id uuid;
BEGIN
  SELECT s.id,w.id INTO v_store_id,v_waiter_id
  FROM public.stores s JOIN public.store_guest_waiters w ON w.store_id=s.id
  WHERE s.slug=lower(trim(coalesce(p_store_slug,''))) AND s.approval_status='approved'
    AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE
    AND w.token_hash=extensions.digest(coalesce(p_token,''),'sha256') AND w.revoked_at IS NULL
  LIMIT 1;
  IF v_waiter_id IS NULL THEN RAISE EXCEPTION 'Link do garçom removido ou inválido.'; END IF;
  RETURN public.ensure_store_table_call_qr_token(v_store_id,p_table_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.waiter_guest_table_call_qr_token(text,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.waiter_guest_table_call_qr_token(text,text,uuid) TO anon,authenticated;

-- Replace both public entry points with token-checked signatures and revoke the
-- prior number-only overloads from the first draft.
CREATE OR REPLACE FUNCTION public.request_table_waiter_call(
  p_store_slug text,p_table_number integer,p_table_token text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store public.stores%rowtype; v_table public.store_tables%rowtype;
        v_pending public.store_table_waiter_calls%rowtype; v_last_requested timestamptz; v_call_id uuid;
BEGIN
  IF p_table_number IS NULL OR p_table_number NOT BETWEEN 1 AND 20 THEN RAISE EXCEPTION 'Mesa inválida.'; END IF;
  IF coalesce(p_table_token,'') !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'QR da mesa inválido. Use o QR impresso pela loja.'; END IF;
  SELECT * INTO v_store FROM public.stores WHERE slug=lower(trim(coalesce(p_store_slug,'')))
    AND approval_status='approved' AND is_published IS TRUE AND table_service_enabled IS TRUE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cardápio indisponível para chamado de garçom.'; END IF;
  SELECT t.* INTO v_table FROM public.store_tables t
  JOIN public.store_table_call_qr_tokens q ON q.store_id=t.store_id AND q.table_id=t.id
  WHERE t.store_id=v_store.id AND t.table_number=p_table_number AND t.is_active IS TRUE
    AND q.token_hash=extensions.digest(p_table_token,'sha256');
  IF NOT FOUND THEN RAISE EXCEPTION 'QR da mesa inválido. Use o QR impresso pela loja.'; END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text||':'||v_table.id::text,0));
  SELECT * INTO v_pending FROM public.store_table_waiter_calls
    WHERE store_id=v_store.id AND table_id=v_table.id AND resolved_at IS NULL
    ORDER BY requested_at DESC LIMIT 1;
  IF FOUND THEN RETURN jsonb_build_object('accepted',true,'already_pending',true,'table_number',v_table.table_number); END IF;
  SELECT max(requested_at) INTO v_last_requested FROM public.store_table_waiter_calls
    WHERE store_id=v_store.id AND table_id=v_table.id;
  IF v_last_requested IS NOT NULL AND v_last_requested>now()-interval '30 seconds' THEN
    RETURN jsonb_build_object('accepted',false,
      'cooldown_seconds',greatest(1,ceil(30-extract(epoch FROM (now()-v_last_requested)))::integer),
      'table_number',v_table.table_number);
  END IF;
  INSERT INTO public.store_table_waiter_calls(store_id,table_id,table_number)
    VALUES(v_store.id,v_table.id,v_table.table_number) RETURNING id INTO v_call_id;
  RETURN jsonb_build_object('accepted',true,'already_pending',false,'call_id',v_call_id,'table_number',v_table.table_number);
END;
$function$;
REVOKE ALL ON FUNCTION public.request_table_waiter_call(text,integer) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.request_table_waiter_call(text,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_table_waiter_call(text,integer,text) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.get_public_table_waiter_call_status(
  p_store_slug text,p_table_number integer,p_table_token text
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid; v_table_id uuid;
BEGIN
  IF p_table_number IS NULL OR p_table_number NOT BETWEEN 1 AND 20
     OR coalesce(p_table_token,'') !~ '^[0-9a-f]{64}$' THEN
    RETURN jsonb_build_object('valid',false,'pending',false);
  END IF;
  SELECT s.id,t.id INTO v_store_id,v_table_id
  FROM public.stores s JOIN public.store_tables t ON t.store_id=s.id
  JOIN public.store_table_call_qr_tokens q ON q.store_id=t.store_id AND q.table_id=t.id
  WHERE s.slug=lower(trim(coalesce(p_store_slug,''))) AND s.approval_status='approved'
    AND s.is_published IS TRUE AND s.table_service_enabled IS TRUE
    AND t.table_number=p_table_number AND t.is_active IS TRUE
    AND q.token_hash=extensions.digest(p_table_token,'sha256');
  IF v_table_id IS NULL THEN RETURN jsonb_build_object('valid',false,'pending',false); END IF;
  RETURN jsonb_build_object('valid',true,'pending',EXISTS(
    SELECT 1 FROM public.store_table_waiter_calls c
    WHERE c.store_id=v_store_id AND c.table_id=v_table_id AND c.resolved_at IS NULL
  ));
END;
$function$;
REVOKE ALL ON FUNCTION public.get_public_table_waiter_call_status(text,integer) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_public_table_waiter_call_status(text,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_table_waiter_call_status(text,integer,text) TO anon,authenticated;



insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values
 ('92000000-0000-0000-0000-000000000001','authenticated','authenticated','call-owner@example.invalid','',now(),'{}','{}',now(),now()),
 ('92000000-0000-0000-0000-000000000002','authenticated','authenticated','call-outsider@example.invalid','',now(),'{}','{}',now(),now()),
 ('92000000-0000-0000-0000-000000000003','authenticated','authenticated','call-kitchen@example.invalid','',now(),'{}','{}',now(),now()),
 ('92000000-0000-0000-0000-000000000004','authenticated','authenticated','call-account-waiter@example.invalid','',now(),'{}','{}',now(),now());
insert into public.platform_admins(user_id) values('92000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
insert into public.stores(id,name,slug,owner_user_id,approval_status,business_model,is_published,delivery_enabled,pickup_enabled,table_service_enabled)
values
 ('92000000-0000-0000-0000-000000000011','Waiter call test','waiter-call-920','92000000-0000-0000-0000-000000000001','approved','catalog',true,true,false,true),
 ('92000000-0000-0000-0000-000000000021','Other call test','other-call-920','92000000-0000-0000-0000-000000000002','approved','catalog',true,true,false,true);
insert into public.store_tables(id,store_id,table_number,status,is_active)
values
 ('92000000-0000-0000-0000-000000000012','92000000-0000-0000-0000-000000000011',1,'available',true),
 ('92000000-0000-0000-0000-000000000013','92000000-0000-0000-0000-000000000011',2,'available',true),
 ('92000000-0000-0000-0000-000000000022','92000000-0000-0000-0000-000000000021',1,'available',true);
insert into public.store_members(store_id,user_id,role) values
 ('92000000-0000-0000-0000-000000000011','92000000-0000-0000-0000-000000000003','kitchen'),
 ('92000000-0000-0000-0000-000000000011','92000000-0000-0000-0000-000000000004','waiter');
insert into public.store_waiter_profiles(store_id,user_id,display_name,phone,active)
values('92000000-0000-0000-0000-000000000011','92000000-0000-0000-0000-000000000004','Garçom conta QA','11999998888',true);
select set_config('waiter.call.test.token',public.create_waiter_guest_access('92000000-0000-0000-0000-000000000011','Garçom QA'),true);
select set_config('table.qr.token.one',(public.get_store_table_call_qr_tokens('92000000-0000-0000-0000-000000000011')->0->>'token'),true);
select set_config('table.qr.token.two',(public.get_store_table_call_qr_tokens('92000000-0000-0000-0000-000000000011')->1->>'token'),true);
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000002',true);
select set_config('table.qr.token.other',(public.get_store_table_call_qr_tokens('92000000-0000-0000-0000-000000000021')->0->>'token'),true);
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
delete from public.platform_admins where user_id='92000000-0000-0000-0000-000000000001';

do $$begin
 if current_setting('table.qr.token.one')=current_setting('table.qr.token.two') then raise exception 'FAIL table tokens are not unique'; end if;
 if current_setting('table.qr.token.one')!~'^[0-9a-f]{64}$' then raise exception 'FAIL QR token entropy/format'; end if;
end$$;

-- Public customer must possess the exact token minted for this table.
set local role anon;
do $$declare a jsonb;b jsonb;s jsonb;begin
 a:=public.request_table_waiter_call('waiter-call-920',1,current_setting('table.qr.token.one'));
 b:=public.request_table_waiter_call('waiter-call-920',1,current_setting('table.qr.token.one'));
 s:=public.get_public_table_waiter_call_status('waiter-call-920',1,current_setting('table.qr.token.one'));
 if a->>'accepted'<>'true' or b->>'already_pending'<>'true' or s->>'pending'<>'true' or s->>'valid'<>'true' then
   raise exception 'FAIL valid per-table QR call or deduplication';
 end if;
 if (public.get_public_table_waiter_call_status('waiter-call-920',1,current_setting('table.qr.token.other'))->>'valid')<>'false' then
   raise exception 'FAIL another store QR token accepted';
 end if;
 if pg_catalog.has_table_privilege('anon','public.store_table_waiter_calls','SELECT')
    or pg_catalog.has_table_privilege('anon','public.store_table_call_qr_tokens','SELECT')
    or pg_catalog.has_table_privilege('authenticated','public.store_table_call_qr_tokens','SELECT') then
   raise exception 'FAIL anonymous direct table/token read grant';
 end if;
 if pg_catalog.has_function_privilege('anon','public.request_table_waiter_call(text,integer)','EXECUTE') then
   raise exception 'FAIL legacy number-only request overload is still executable';
 end if;
 begin perform public.request_table_waiter_call('waiter-call-920',1,current_setting('table.qr.token.two')); raise exception 'FAIL token for another table accepted';
 exception when others then if sqlerrm not like 'QR da mesa inválido.%' then raise; end if; end;
 begin perform public.request_table_waiter_call('waiter-call-920',1,current_setting('table.qr.token.other')); raise exception 'FAIL token for another store accepted';
 exception when others then if sqlerrm not like 'QR da mesa inválido.%' then raise; end if; end;
 begin perform public.request_table_waiter_call('waiter-call-920',1,''); raise exception 'FAIL missing QR token accepted';
 exception when others then if sqlerrm not like 'QR da mesa inválido.%' then raise; end if; end;
 begin perform public.request_table_waiter_call('waiter-call-920',20,current_setting('table.qr.token.one')); raise exception 'FAIL inactive table accepted';
 exception when others then if sqlerrm not like 'QR da mesa inválido.%' then raise; end if; end;
end$$;
reset role;

-- Call list and QR token retrieval are tenant/role scoped.
set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 begin j:=public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000011'); raise exception 'FAIL outsider listed calls';
 exception when others then if sqlerrm not like 'Acesso restrito à equipe autorizada%' then raise; end if; end;
 begin j:=public.get_store_table_call_qr_tokens('92000000-0000-0000-0000-000000000011'); raise exception 'FAIL outsider read QR tokens';
 exception when others then if sqlerrm not like 'Acesso restrito ao responsável/caixa%' then raise; end if; end;
end$$;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000003',true);
do $$begin
 begin perform public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000011'); raise exception 'FAIL kitchen listed calls';
 exception when others then if sqlerrm not like 'Acesso restrito à equipe autorizada%' then raise; end if; end;
 begin perform public.get_store_table_call_qr_tokens('92000000-0000-0000-0000-000000000011'); raise exception 'FAIL kitchen read QR tokens';
 exception when others then if sqlerrm not like 'Acesso restrito ao responsável/caixa%' then raise; end if; end;
end$$;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
do $$declare j jsonb;call_id uuid;begin
 j:=public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000011');
 if jsonb_array_length(j)<>1 or j->0->>'table_number'<>'1' then raise exception 'FAIL staff list'; end if;
 call_id:=(j->0->>'id')::uuid;
 begin perform public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000021'); raise exception 'FAIL owner listed another store';
 exception when others then if sqlerrm not like 'Acesso restrito à equipe autorizada%' then raise; end if; end;
 perform public.resolve_store_table_waiter_call('92000000-0000-0000-0000-000000000011',call_id);
 if jsonb_array_length(public.list_store_table_waiter_calls('92000000-0000-0000-0000-000000000011'))<>0 then raise exception 'FAIL call resolve'; end if;
 if (public.get_public_table_waiter_call_status('waiter-call-920',1,current_setting('table.qr.token.one'))->>'pending')<>'false' then raise exception 'FAIL public status after resolution'; end if;
end$$;
reset role;

-- The waiter link is allowed to construct the same stable QR, but no other store/table token.
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
select pg_sleep(0.05);
set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000004',true);
do $$declare waiter_qr text;begin
 waiter_qr:=public.waiter_account_table_call_qr_token('waiter-call-920','92000000-0000-0000-0000-000000000012');
 if waiter_qr<>current_setting('table.qr.token.one') then raise exception 'FAIL authenticated waiter QR token differs from owner QR'; end if;
 begin perform public.waiter_account_table_call_qr_token('other-call-920','92000000-0000-0000-0000-000000000022'); raise exception 'FAIL authenticated waiter obtained another store token';
 exception when others then if sqlerrm not like 'Acesso de garçom inválido%' then raise; end if; end;
end$$;
reset role;
set local role anon;
do $$declare waiter_qr text;begin
 waiter_qr:=public.waiter_guest_table_call_qr_token('waiter-call-920',current_setting('waiter.call.test.token'),'92000000-0000-0000-0000-000000000013');
 if waiter_qr<>current_setting('table.qr.token.two') then raise exception 'FAIL waiter QR token differs from owner QR'; end if;
 begin perform public.waiter_guest_table_call_qr_token('waiter-call-920','invalid-token','92000000-0000-0000-0000-000000000013'); raise exception 'FAIL invalid waiter link returned table token';
 exception when others then if sqlerrm not like 'Link do garçom removido ou inválido.%' then raise; end if; end;
end$$;
select public.request_table_waiter_call('waiter-call-920',2,current_setting('table.qr.token.two'));
do $$declare j jsonb;call_id uuid;begin
 j:=public.waiter_guest_list_table_waiter_calls('waiter-call-920',current_setting('waiter.call.test.token'));
 if jsonb_array_length(j)<>1 then raise exception 'FAIL guest waiter cannot see pending call'; end if;
 call_id:=(j->0->>'id')::uuid;
 perform public.waiter_guest_resolve_table_waiter_call('waiter-call-920',current_setting('waiter.call.test.token'),call_id);
 if jsonb_array_length(public.waiter_guest_list_table_waiter_calls('waiter-call-920',current_setting('waiter.call.test.token')))<>0 then raise exception 'FAIL guest resolve'; end if;
 begin perform public.waiter_guest_list_table_waiter_calls('waiter-call-920','invalid-token'); raise exception 'FAIL invalid guest token accepted';
 exception when others then if sqlerrm not like 'Link do garçom removido ou inválido.%' then raise; end if; end;
end$$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
do $$declare j jsonb;waiter_id uuid;begin
 j:=public.waiter_guest_admin_list('92000000-0000-0000-0000-000000000011');
 select (w->>'waiter_id')::uuid into waiter_id from jsonb_array_elements(j->'waiters') w where w->>'display_name'='Garçom QA';
 if waiter_id is null then raise exception 'FAIL cannot locate fixture waiter'; end if;
 perform public.revoke_waiter_guest_access('92000000-0000-0000-0000-000000000011',waiter_id);
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.waiter_guest_list_table_waiter_calls('waiter-call-920',current_setting('waiter.call.test.token')); raise exception 'FAIL revoked guest token accepted';
 exception when others then if sqlerrm not like 'Link do garçom removido ou inválido.%' then raise; end if; end;
end$$;
reset role;
-- Fixture clock adjustment: simulate passage beyond the server-side cooldown.
update public.store_table_waiter_calls set requested_at=now()-interval '31 seconds'
 where store_id='92000000-0000-0000-0000-000000000011' and table_id='92000000-0000-0000-0000-000000000013';
set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);
select public.open_store_table('92000000-0000-0000-0000-000000000013');
do $$declare j jsonb;begin
 j:=public.request_table_waiter_call('waiter-call-920',2,current_setting('table.qr.token.two'));
 if j->>'accepted'<>'true' or (public.get_public_table_waiter_call_status('waiter-call-920',2,current_setting('table.qr.token.two'))->>'pending')<>'true' then
   raise exception 'FAIL call must be pending before table release';
 end if;
end$$;
select public.close_store_table('92000000-0000-0000-0000-000000000013');
do $$begin
 if (public.get_public_table_waiter_call_status('waiter-call-920',2,current_setting('table.qr.token.two'))->>'pending')<>'false' then raise exception 'FAIL pending call not retired on release'; end if;
end$$;
reset role;
select 'PASS: per-table QR token validation, cross-table/store and missing-token denial, private token table, owner/cashier access boundary, guest waiter QR access, call roles, dedupe/revocation, and table-release cleanup; rollback.' AS result;
rollback;
