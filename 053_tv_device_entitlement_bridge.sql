-- Enforce the currently provisioned customer-central TV add-on seats at pairing and playback.
-- Stores without a central account/TV add-on continue to receive the legacy base seat.
CREATE OR REPLACE FUNCTION public.complete_store_tv_terminal_pairing(p_token text,p_store_id uuid,p_terminal_name text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_id uuid; v_name text; v_slug text; v_license uuid;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Entre com uma conta administradora da loja para parear a TV.'; END IF;
 IF p_token IS NULL OR length(p_token)<>64 OR p_token !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'QR inválido ou expirado.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.is_published=true AND s.approval_status='approved') THEN RAISE EXCEPTION 'Esta loja ainda não está aprovada e publicada.'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_store_id::text,815927));
 SELECT id INTO v_license FROM public.store_tv_licenses WHERE store_id=p_store_id AND status='active' AND NOT EXISTS(SELECT 1 FROM public.store_tv_terminals t WHERE t.license_id=store_tv_licenses.id AND t.paired_at IS NOT NULL AND t.is_active=true) ORDER BY CASE license_kind WHEN 'base' THEN 0 ELSE 1 END,created_at,id LIMIT 1 FOR UPDATE;
 IF v_license IS NULL THEN RAISE EXCEPTION 'Não há uma licença de TV livre para esta loja.'; END IF;
 UPDATE public.store_tv_terminals t SET store_id=p_store_id,license_id=v_license,terminal_name=left(coalesce(nullif(trim(p_terminal_name),''),t.terminal_name),80),pairing_token_hash=NULL,pairing_expires_at=NULL,paired_at=now(),last_seen_at=now(),updated_at=now()
 WHERE t.store_id IS NULL AND t.paired_at IS NULL AND t.is_active=true AND t.pairing_token_hash=encode(extensions.digest(p_token,'sha256'),'hex') AND t.pairing_expires_at>now()
 RETURNING t.id,t.terminal_name INTO v_id,v_name;
 IF v_id IS NULL THEN RAISE EXCEPTION 'QR expirado ou já utilizado. Gere outro QR na TV.'; END IF;
 SELECT slug INTO v_slug FROM public.stores WHERE id=p_store_id;
 RETURN jsonb_build_object('terminal_id',v_id,'store_slug',v_slug,'terminal_name',v_name,'license_id',v_license);
END;$function$;
CREATE OR REPLACE FUNCTION public.get_store_tv_terminal_content(p_terminal_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid; v_slug text; v_license uuid;
BEGIN
 SELECT t.store_id,s.slug,t.license_id INTO v_store_id,v_slug,v_license FROM public.store_tv_terminals t JOIN public.stores s ON s.id=t.store_id
 WHERE t.id=p_terminal_id AND t.is_active=true AND t.paired_at IS NOT NULL AND s.is_published=true AND s.approval_status='approved';
 IF v_store_id IS NULL THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.store_tv_licenses l WHERE l.id=v_license AND l.store_id=v_store_id AND l.status='active') THEN RETURN NULL; END IF;
 UPDATE public.store_tv_terminals SET last_seen_at=now() WHERE id=p_terminal_id;
 RETURN jsonb_build_object('store_slug',v_slug,'store_id',v_store_id,'license_id',v_license);
END;$function$;
REVOKE ALL ON FUNCTION public.complete_store_tv_terminal_pairing(text,uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.complete_store_tv_terminal_pairing(text,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.get_store_tv_terminal_content(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_store_tv_terminal_content(uuid) TO anon,authenticated;
