-- Published migration promoted from the reviewed draft. Apply after 20261207140000_table_waiter_calls.sql where applicable.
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
