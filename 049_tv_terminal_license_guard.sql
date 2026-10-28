CREATE OR REPLACE FUNCTION public.customer_tv_terminal_license_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.stores s WHERE s.id=NEW.store_id AND s.is_published=true AND s.approval_status='approved') THEN RAISE EXCEPTION 'A loja precisa estar aprovada e publicada.'; END IF;
 IF public.is_platform_admin() THEN RETURN NEW; END IF;
 IF NEW.paired_at IS NULL THEN RAISE EXCEPTION 'A tela precisa ser vinculada ao terminal por meio do QR.'; END IF;
 IF NOT public.is_store_admin(NEW.store_id) THEN RAISE EXCEPTION 'Somente o administrador da loja pode cadastrar esta tela.'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.customer_tv_screens sc WHERE sc.store_id=NEW.store_id AND sc.is_active=true AND (sc.license_id IS NOT NULL OR NOT EXISTS (SELECT 1 FROM public.customer_feature_license_assignments la JOIN public.customer_feature_licenses l ON l.id=la.license_id WHERE la.store_id=NEW.store_id AND la.feature_key='tv_screen' AND l.status='active'))) THEN RAISE EXCEPTION 'Esta loja não tem uma licença ativa de TV disponível.'; END IF;
 RETURN NEW;
END;$function$;
DROP TRIGGER IF EXISTS customer_tv_terminal_license_guard_trg ON public.store_tv_terminals;
CREATE TRIGGER customer_tv_terminal_license_guard_trg BEFORE INSERT OR UPDATE OF store_id,paired_at,is_active ON public.store_tv_terminals FOR EACH ROW WHEN (NEW.store_id IS NOT NULL AND NEW.paired_at IS NOT NULL AND NEW.is_active=true) EXECUTE FUNCTION public.customer_tv_terminal_license_guard();
