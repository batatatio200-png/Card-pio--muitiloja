ALTER TABLE public.store_tv_terminals ALTER COLUMN store_id DROP NOT NULL;
ALTER TABLE public.store_tv_terminals DROP CONSTRAINT IF EXISTS store_tv_terminals_store_id_fkey;
ALTER TABLE public.store_tv_terminals ADD CONSTRAINT store_tv_terminals_store_id_fkey FOREIGN KEY(store_id) REFERENCES public.stores(id) ON DELETE CASCADE;
DROP FUNCTION IF EXISTS public.start_store_tv_terminal_pairing(uuid,text);
DROP FUNCTION IF EXISTS public.complete_store_tv_terminal_pairing(text);
CREATE OR REPLACE FUNCTION public.create_tv_terminal_pairing_request(p_terminal_name text DEFAULT 'TV / Totem')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_id uuid; v_token text; v_name text;
BEGIN
 v_name:=left(coalesce(nullif(trim(p_terminal_name),''),'TV / Totem'),80);
 DELETE FROM public.store_tv_terminals WHERE store_id IS NULL AND paired_at IS NULL AND pairing_expires_at < now();
 v_token:=encode(gen_random_bytes(32),'hex');
 INSERT INTO public.store_tv_terminals(store_id,terminal_name,pairing_token_hash,pairing_expires_at,paired_at,is_active,updated_at)
 VALUES(NULL,v_name,encode(digest(v_token,'sha256'),'hex'),now()+interval '5 minutes',NULL,true,now()) RETURNING id INTO v_id;
 RETURN jsonb_build_object('terminal_id',v_id,'token',v_token,'expires_at',now()+interval '5 minutes');
END;$function$;
CREATE OR REPLACE FUNCTION public.complete_store_tv_terminal_pairing(p_token text,p_store_id uuid,p_terminal_name text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_id uuid; v_name text; v_slug text;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Entre no ADM com uma conta administradora da loja para parear a TV.'; END IF;
 IF p_token IS NULL OR length(p_token)<>64 OR p_token !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'QR inválido ou expirado.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.is_published=true AND s.approval_status='approved') THEN RAISE EXCEPTION 'Esta loja ainda não está aprovada e publicada.'; END IF;
 UPDATE public.store_tv_terminals t SET store_id=p_store_id,terminal_name=left(coalesce(nullif(trim(p_terminal_name),''),t.terminal_name),80),pairing_token_hash=NULL,pairing_expires_at=NULL,paired_at=now(),last_seen_at=now(),updated_at=now()
 WHERE t.store_id IS NULL AND t.paired_at IS NULL AND t.is_active=true AND t.pairing_token_hash=encode(digest(p_token,'sha256'),'hex') AND t.pairing_expires_at>now()
 RETURNING t.id,t.terminal_name INTO v_id,v_name;
 IF v_id IS NULL THEN RAISE EXCEPTION 'QR expirado ou já utilizado. Gere um novo QR na TV.'; END IF;
 SELECT s.slug INTO v_slug FROM public.stores s WHERE s.id=p_store_id;
 RETURN jsonb_build_object('terminal_id',v_id,'store_slug',v_slug,'terminal_name',v_name);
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
REVOKE ALL ON FUNCTION public.create_tv_terminal_pairing_request(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_tv_terminal_pairing_request(text) TO anon,authenticated;
REVOKE ALL ON FUNCTION public.complete_store_tv_terminal_pairing(text,uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.complete_store_tv_terminal_pairing(text,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.get_store_tv_terminal_content(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_store_tv_terminal_content(uuid) TO anon,authenticated;
