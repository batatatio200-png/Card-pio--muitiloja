CREATE OR REPLACE FUNCTION public.customer_tv_terminal_license_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.stores s WHERE s.id=NEW.store_id AND s.is_published=true AND s.approval_status='approved') THEN RAISE EXCEPTION 'A loja precisa estar aprovada e publicada.'; END IF;
 IF NEW.paired_at IS NULL OR NEW.license_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.store_tv_licenses l WHERE l.id=NEW.license_id AND l.store_id=NEW.store_id AND l.status='active') THEN RAISE EXCEPTION 'Terminal precisa de uma licença de TV ativa.'; END IF;
 IF NOT public.is_platform_admin() AND NOT public.is_store_admin(NEW.store_id) THEN RAISE EXCEPTION 'Somente o administrador da loja pode vincular esta TV.'; END IF;
 RETURN NEW;
END;$function$;
DROP TRIGGER IF EXISTS customer_tv_terminal_license_guard_trg ON public.store_tv_terminals;
CREATE TRIGGER customer_tv_terminal_license_guard_trg BEFORE INSERT OR UPDATE OF store_id,license_id,paired_at,is_active ON public.store_tv_terminals FOR EACH ROW WHEN (NEW.store_id IS NOT NULL AND NEW.paired_at IS NOT NULL AND NEW.is_active=true) EXECUTE FUNCTION public.customer_tv_terminal_license_guard();
