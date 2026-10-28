CREATE OR REPLACE FUNCTION public.create_tv_terminal_pairing_request(p_terminal_name text DEFAULT 'TV / Totem')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_id uuid; v_token text; v_name text;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre com uma conta autenticada para gerar o QR.'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.store_members m WHERE m.user_id=auth.uid() AND m.role IN ('owner','admin')) AND NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Acesso não autorizado.'; END IF;
 PERFORM pg_advisory_xact_lock(407249102813::bigint);
 v_name:=left(coalesce(nullif(trim(p_terminal_name),''),'TV / Totem'),80);
 DELETE FROM public.store_tv_terminals WHERE store_id IS NULL AND paired_at IS NULL;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 INSERT INTO public.store_tv_terminals(store_id,terminal_name,pairing_token_hash,pairing_expires_at,paired_at,is_active,updated_at)
 VALUES(NULL,v_name,encode(extensions.digest(v_token,'sha256'),'hex'),now()+interval '5 minutes',NULL,true,now()) RETURNING id INTO v_id;
 RETURN jsonb_build_object('terminal_id',v_id,'token',v_token,'expires_at',now()+interval '5 minutes');
END;$function$;
REVOKE ALL ON FUNCTION public.create_tv_terminal_pairing_request(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_tv_terminal_pairing_request(text) TO authenticated;
