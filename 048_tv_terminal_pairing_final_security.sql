DROP POLICY IF EXISTS store_tv_terminals_admin_read ON public.store_tv_terminals;
CREATE POLICY store_tv_terminals_admin_read ON public.store_tv_terminals FOR SELECT TO authenticated
USING (store_id IS NOT NULL AND public.is_store_admin(store_id));
GRANT SELECT ON public.store_tv_terminals TO authenticated;
CREATE OR REPLACE FUNCTION public.create_tv_terminal_pairing_request(p_terminal_name text DEFAULT 'TV / Totem')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_id uuid; v_token text; v_name text;
BEGIN
 PERFORM pg_advisory_xact_lock(407249102813::bigint);
 v_name:=left(coalesce(nullif(trim(p_terminal_name),''),'TV / Totem'),80);
 DELETE FROM public.store_tv_terminals WHERE store_id IS NULL AND paired_at IS NULL;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 INSERT INTO public.store_tv_terminals(store_id,terminal_name,pairing_token_hash,pairing_expires_at,paired_at,is_active,updated_at)
 VALUES(NULL,v_name,encode(extensions.digest(v_token,'sha256'),'hex'),now()+interval '5 minutes',NULL,true,now()) RETURNING id INTO v_id;
 RETURN jsonb_build_object('terminal_id',v_id,'token',v_token,'expires_at',now()+interval '5 minutes');
END;$function$;
CREATE OR REPLACE FUNCTION public.get_store_tv_terminal_content(p_terminal_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_store_id uuid; v_slug text;
BEGIN
 SELECT t.store_id,s.slug INTO v_store_id,v_slug FROM public.store_tv_terminals t JOIN public.stores s ON s.id=t.store_id
 WHERE t.id=p_terminal_id AND t.is_active=true AND t.paired_at IS NOT NULL AND s.is_published=true AND s.approval_status='approved';
 IF v_store_id IS NULL THEN RETURN NULL; END IF;
 UPDATE public.store_tv_terminals SET last_seen_at=now() WHERE id=p_terminal_id;
 RETURN jsonb_build_object('store_slug',v_slug,'store_id',v_store_id);
END;$function$;
REVOKE ALL ON FUNCTION public.get_store_tv_terminal_content(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_store_tv_terminal_content(uuid) TO anon,authenticated;
