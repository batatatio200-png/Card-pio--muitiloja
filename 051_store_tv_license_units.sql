-- One base TV seat per store; add-on seats are independent units, each assigned to at most one active terminal.
CREATE TABLE IF NOT EXISTS public.store_tv_licenses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  license_kind text NOT NULL CHECK (license_kind IN ('base','addon')),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended','revoked')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(store_id,id)
);
CREATE UNIQUE INDEX IF NOT EXISTS store_tv_one_base_license_per_store_idx ON public.store_tv_licenses(store_id) WHERE license_kind='base';
CREATE INDEX IF NOT EXISTS store_tv_licenses_store_active_idx ON public.store_tv_licenses(store_id,status,license_kind);
ALTER TABLE public.store_tv_terminals ADD COLUMN IF NOT EXISTS license_id uuid;
ALTER TABLE public.store_tv_terminals DROP CONSTRAINT IF EXISTS store_tv_terminals_license_fk;
ALTER TABLE public.store_tv_terminals ADD CONSTRAINT store_tv_terminals_license_fk FOREIGN KEY(store_id,license_id) REFERENCES public.store_tv_licenses(store_id,id) ON DELETE RESTRICT;
DROP INDEX IF EXISTS public.store_tv_terminals_one_active_per_store_idx;
CREATE UNIQUE INDEX IF NOT EXISTS store_tv_terminals_one_active_per_license_idx ON public.store_tv_terminals(license_id) WHERE license_id IS NOT NULL AND paired_at IS NOT NULL AND is_active=true;
ALTER TABLE public.store_tv_licenses ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS store_tv_licenses_admin_read ON public.store_tv_licenses;
CREATE POLICY store_tv_licenses_admin_read ON public.store_tv_licenses FOR SELECT TO authenticated USING (public.is_store_admin(store_id));
DROP POLICY IF EXISTS store_tv_licenses_platform_manage ON public.store_tv_licenses;
CREATE POLICY store_tv_licenses_platform_manage ON public.store_tv_licenses FOR ALL TO authenticated USING (public.is_platform_admin()) WITH CHECK (public.is_platform_admin());
REVOKE ALL ON public.store_tv_licenses FROM PUBLIC,anon;
GRANT SELECT ON public.store_tv_licenses TO authenticated;
GRANT INSERT,UPDATE,DELETE ON public.store_tv_licenses TO authenticated;
INSERT INTO public.store_tv_licenses(store_id,license_kind,status)
SELECT s.id,'base',CASE WHEN s.is_published=true AND s.approval_status='approved' THEN 'active' ELSE 'suspended' END FROM public.stores s
WHERE NOT EXISTS (SELECT 1 FROM public.store_tv_licenses l WHERE l.store_id=s.id AND l.license_kind='base');
DROP TRIGGER IF EXISTS customer_tv_terminal_license_guard_trg ON public.store_tv_terminals;
CREATE OR REPLACE FUNCTION public.customer_tv_terminal_license_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.stores s WHERE s.id=NEW.store_id AND s.is_published=true AND s.approval_status='approved') THEN RAISE EXCEPTION 'A loja precisa estar aprovada e publicada.'; END IF;
 IF NEW.paired_at IS NULL OR NEW.license_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.store_tv_licenses l WHERE l.id=NEW.license_id AND l.store_id=NEW.store_id AND l.status='active') THEN RAISE EXCEPTION 'Terminal precisa de uma licença de TV ativa.'; END IF;
 IF NOT public.is_platform_admin() AND NOT public.is_store_admin(NEW.store_id) THEN RAISE EXCEPTION 'Somente o administrador da loja pode vincular esta TV.'; END IF;
 RETURN NEW;
END;$function$;
CREATE TRIGGER customer_tv_terminal_license_guard_trg BEFORE INSERT OR UPDATE OF store_id,license_id,paired_at,is_active ON public.store_tv_terminals FOR EACH ROW WHEN (NEW.store_id IS NOT NULL AND NEW.paired_at IS NOT NULL AND NEW.is_active=true) EXECUTE FUNCTION public.customer_tv_terminal_license_guard();
CREATE OR REPLACE FUNCTION public.complete_store_tv_terminal_pairing(p_token text,p_store_id uuid,p_terminal_name text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_id uuid; v_name text; v_slug text; v_license uuid;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Entre no ADM com uma conta administradora da loja para parear a TV.'; END IF;
 IF p_token IS NULL OR length(p_token)<>64 OR p_token !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'QR inválido ou expirado.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.is_published=true AND s.approval_status='approved') THEN RAISE EXCEPTION 'Esta loja ainda não está aprovada e publicada.'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_store_id::text, 815927));
 SELECT l.id INTO v_license FROM public.store_tv_licenses l
 WHERE l.store_id=p_store_id AND l.status='active'
 AND NOT EXISTS(SELECT 1 FROM public.store_tv_terminals t WHERE t.license_id=l.id AND t.paired_at IS NOT NULL AND t.is_active=true)
 ORDER BY CASE l.license_kind WHEN 'base' THEN 0 ELSE 1 END,l.created_at,l.id
 FOR UPDATE OF l SKIP LOCKED LIMIT 1;
 IF v_license IS NULL THEN RAISE EXCEPTION 'Esta loja não tem uma licença de TV disponível. Libere um terminal ou solicite uma licença adicional.'; END IF;
 UPDATE public.store_tv_terminals t SET store_id=p_store_id,license_id=v_license,terminal_name=left(coalesce(nullif(trim(p_terminal_name),''),t.terminal_name),80),pairing_token_hash=NULL,pairing_expires_at=NULL,paired_at=now(),last_seen_at=now(),updated_at=now()
 WHERE t.store_id IS NULL AND t.paired_at IS NULL AND t.is_active=true AND t.pairing_token_hash=encode(extensions.digest(p_token,'sha256'),'hex') AND t.pairing_expires_at>now()
 RETURNING t.id,t.terminal_name INTO v_id,v_name;
 IF v_id IS NULL THEN RAISE EXCEPTION 'QR expirado ou já utilizado. Gere um novo QR na TV.'; END IF;
 SELECT s.slug INTO v_slug FROM public.stores s WHERE s.id=p_store_id;
 RETURN jsonb_build_object('terminal_id',v_id,'store_slug',v_slug,'terminal_name',v_name,'license_id',v_license);
END;$function$;
CREATE OR REPLACE FUNCTION public.deactivate_store_tv_terminal(p_terminal_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid;
BEGIN
 SELECT store_id INTO v_store_id FROM public.store_tv_terminals WHERE id=p_terminal_id FOR UPDATE;
 IF v_store_id IS NULL OR auth.uid() IS NULL OR NOT public.is_store_admin(v_store_id) THEN RAISE EXCEPTION 'Terminal não encontrado ou acesso não autorizado.'; END IF;
 UPDATE public.store_tv_terminals SET is_active=false,license_id=NULL,pairing_token_hash=NULL,pairing_expires_at=NULL,updated_at=now() WHERE id=p_terminal_id;
 RETURN true;
END;$function$;
CREATE OR REPLACE FUNCTION public.issue_store_tv_addon_license(p_store_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_id uuid;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Somente o administrador da plataforma pode emitir uma licença adicional de TV.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores WHERE id=p_store_id) THEN RAISE EXCEPTION 'Loja não encontrada.'; END IF;
 INSERT INTO public.store_tv_licenses(store_id,license_kind,status) VALUES(p_store_id,'addon','active') RETURNING id INTO v_id;
 RETURN v_id;
END;$function$;
REVOKE ALL ON FUNCTION public.issue_store_tv_addon_license(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.issue_store_tv_addon_license(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.complete_store_tv_terminal_pairing(text,uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.complete_store_tv_terminal_pairing(text,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.deactivate_store_tv_terminal(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.deactivate_store_tv_terminal(uuid) TO authenticated;
