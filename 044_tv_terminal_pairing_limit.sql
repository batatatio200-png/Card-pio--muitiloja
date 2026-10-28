CREATE OR REPLACE FUNCTION public.complete_store_tv_terminal_pairing(p_token text,p_store_id uuid,p_terminal_name text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_id uuid; v_name text; v_slug text;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Entre no ADM com uma conta administradora da loja para parear a TV.'; END IF;
 IF p_token IS NULL OR length(p_token)<>64 OR p_token !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'QR inválido ou expirado.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.is_published=true AND s.approval_status='approved') THEN RAISE EXCEPTION 'Esta loja ainda não está aprovada e publicada.'; END IF;
 IF EXISTS(SELECT 1 FROM public.store_tv_terminals t WHERE t.store_id=p_store_id AND t.paired_at IS NOT NULL AND t.is_active=true) THEN RAISE EXCEPTION 'Esta loja já tem uma TV ativa. Desative o terminal atual ou libere uma licença adicional.'; END IF;
 UPDATE public.store_tv_terminals t SET store_id=p_store_id,terminal_name=left(coalesce(nullif(trim(p_terminal_name),''),t.terminal_name),80),pairing_token_hash=NULL,pairing_expires_at=NULL,paired_at=now(),last_seen_at=now(),updated_at=now()
 WHERE t.store_id IS NULL AND t.paired_at IS NULL AND t.is_active=true AND t.pairing_token_hash=encode(digest(p_token,'sha256'),'hex') AND t.pairing_expires_at>now()
 RETURNING t.id,t.terminal_name INTO v_id,v_name;
 IF v_id IS NULL THEN RAISE EXCEPTION 'QR expirado ou já utilizado. Gere um novo QR na TV.'; END IF;
 SELECT s.slug INTO v_slug FROM public.stores s WHERE s.id=p_store_id;
 RETURN jsonb_build_object('terminal_id',v_id,'store_slug',v_slug,'terminal_name',v_name);
END;$function$;
CREATE OR REPLACE FUNCTION public.deactivate_store_tv_terminal(p_terminal_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_store_id uuid;
BEGIN
 SELECT store_id INTO v_store_id FROM public.store_tv_terminals WHERE id=p_terminal_id FOR UPDATE;
 IF v_store_id IS NULL OR auth.uid() IS NULL OR NOT public.is_store_admin(v_store_id) THEN RAISE EXCEPTION 'Terminal não encontrado ou acesso não autorizado.'; END IF;
 UPDATE public.store_tv_terminals SET is_active=false,pairing_token_hash=NULL,pairing_expires_at=NULL,updated_at=now() WHERE id=p_terminal_id;
 RETURN true;
END;$function$;
REVOKE ALL ON FUNCTION public.complete_store_tv_terminal_pairing(text,uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.complete_store_tv_terminal_pairing(text,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.deactivate_store_tv_terminal(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.deactivate_store_tv_terminal(uuid) TO authenticated;
