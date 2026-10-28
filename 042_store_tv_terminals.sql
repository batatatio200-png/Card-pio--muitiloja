CREATE TABLE IF NOT EXISTS public.store_tv_terminals (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
 terminal_name text NOT NULL DEFAULT 'TV / Totem',
 pairing_token_hash text UNIQUE,
 pairing_expires_at timestamptz,
 paired_at timestamptz,
 is_active boolean NOT NULL DEFAULT true,
 last_seen_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CHECK (pairing_token_hash IS NULL OR pairing_token_hash ~ '^[0-9a-f]{64}$')
);
CREATE INDEX IF NOT EXISTS store_tv_terminals_store_idx ON public.store_tv_terminals(store_id,created_at);
CREATE INDEX IF NOT EXISTS store_tv_terminals_pair_expiry_idx ON public.store_tv_terminals(pairing_expires_at) WHERE pairing_token_hash IS NOT NULL;
ALTER TABLE public.store_tv_terminals ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS store_tv_terminals_admin_read ON public.store_tv_terminals;
CREATE POLICY store_tv_terminals_admin_read ON public.store_tv_terminals FOR SELECT TO authenticated USING (public.is_store_admin(store_id));
REVOKE ALL ON public.store_tv_terminals FROM anon, authenticated;
GRANT SELECT ON public.store_tv_terminals TO authenticated;
DROP FUNCTION IF EXISTS public.start_store_tv_terminal_pairing(uuid,text);
CREATE FUNCTION public.start_store_tv_terminal_pairing(p_store_id uuid,p_terminal_name text DEFAULT 'TV / Totem')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_id uuid; v_token text; v_name text;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Somente um administrador desta loja pode criar o pareamento.'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.is_published=true AND s.approval_status='approved') THEN RAISE EXCEPTION 'A loja precisa estar aprovada e publicada.'; END IF;
 v_name:=left(coalesce(nullif(trim(p_terminal_name),''),'TV / Totem'),80);
 v_token:=encode(gen_random_bytes(32),'hex');
 INSERT INTO public.store_tv_terminals(store_id,terminal_name,pairing_token_hash,pairing_expires_at,paired_at,is_active,updated_at)
 VALUES(p_store_id,v_name,encode(digest(v_token,'sha256'),'hex'),now()+interval '5 minutes',NULL,true,now()) RETURNING id INTO v_id;
 RETURN jsonb_build_object('terminal_id',v_id,'token',v_token,'expires_at',now()+interval '5 minutes','store_name',(SELECT s.name FROM public.stores s WHERE s.id=p_store_id),'store_slug',(SELECT s.slug FROM public.stores s WHERE s.id=p_store_id));
END;$function$;
DROP FUNCTION IF EXISTS public.complete_store_tv_terminal_pairing(text);
CREATE FUNCTION public.complete_store_tv_terminal_pairing(p_token text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_store_id uuid; v_name text; v_slug text; v_terminal uuid;
BEGIN
 IF p_token IS NULL OR length(p_token)<>64 OR p_token !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'QR inválido ou expirado.'; END IF;
 UPDATE public.store_tv_terminals t SET pairing_token_hash=NULL,pairing_expires_at=NULL,paired_at=now(),last_seen_at=now(),updated_at=now()
 WHERE t.pairing_token_hash=encode(digest(p_token,'sha256'),'hex') AND t.pairing_expires_at>now() AND t.is_active=true
 AND EXISTS(SELECT 1 FROM public.stores s WHERE s.id=t.store_id AND s.is_published=true AND s.approval_status='approved')
 RETURNING t.id,t.store_id,t.terminal_name INTO v_terminal,v_store_id,v_name;
 IF v_terminal IS NULL THEN RAISE EXCEPTION 'QR inválido ou expirado. Gere um novo QR na tela.'; END IF;
 SELECT s.slug INTO v_slug FROM public.stores s WHERE s.id=v_store_id;
 RETURN jsonb_build_object('terminal_id',v_terminal,'store_slug',v_slug,'terminal_name',v_name);
END;$function$;
DROP FUNCTION IF EXISTS public.get_store_tv_terminal_content(uuid);
CREATE FUNCTION public.get_store_tv_terminal_content(p_terminal_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE v_store_id uuid; v_slug text;
BEGIN
 SELECT t.store_id,s.slug INTO v_store_id,v_slug FROM public.store_tv_terminals t JOIN public.stores s ON s.id=t.store_id
 WHERE t.id=p_terminal_id AND t.is_active=true AND t.paired_at IS NOT NULL AND s.is_published=true AND s.approval_status='approved';
 IF v_store_id IS NULL THEN RETURN NULL; END IF;
 UPDATE public.store_tv_terminals SET last_seen_at=now() WHERE id=p_terminal_id;
 RETURN jsonb_build_object('store_slug',v_slug,'store_id',v_store_id);
END;$function$;
REVOKE ALL ON FUNCTION public.start_store_tv_terminal_pairing(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.start_store_tv_terminal_pairing(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.complete_store_tv_terminal_pairing(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.complete_store_tv_terminal_pairing(text) TO anon,authenticated;
REVOKE ALL ON FUNCTION public.get_store_tv_terminal_content(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_store_tv_terminal_content(uuid) TO anon,authenticated;
