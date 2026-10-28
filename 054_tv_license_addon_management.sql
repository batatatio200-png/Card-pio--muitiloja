CREATE OR REPLACE FUNCTION public.issue_store_tv_addon_license(p_store_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_id uuid;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Somente o administrador da plataforma pode emitir uma licença adicional de TV.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores WHERE id=p_store_id) THEN RAISE EXCEPTION 'Loja não encontrada.'; END IF;
 INSERT INTO public.store_tv_licenses(store_id,license_kind,status) VALUES(p_store_id,'addon','active') RETURNING id INTO v_id;
 RETURN v_id;
END;$function$;
CREATE OR REPLACE FUNCTION public.set_store_tv_license_status(p_license_id uuid,p_status text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store uuid; v_kind text;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Somente o administrador da plataforma pode alterar licenças de TV.'; END IF;
 IF p_status NOT IN ('active','suspended','revoked') THEN RAISE EXCEPTION 'Estado de licença inválido.'; END IF;
 SELECT store_id,license_kind INTO v_store,v_kind FROM public.store_tv_licenses WHERE id=p_license_id FOR UPDATE;
 IF v_store IS NULL THEN RAISE EXCEPTION 'Licença não encontrada.'; END IF;
 IF v_kind='base' AND p_status<>'active' THEN RAISE EXCEPTION 'A licença-base da loja não pode ser suspensa por esta ação.'; END IF;
 UPDATE public.store_tv_licenses SET status=p_status,updated_at=now() WHERE id=p_license_id;
 IF p_status<>'active' THEN UPDATE public.store_tv_terminals SET is_active=false,license_id=NULL,updated_at=now() WHERE license_id=p_license_id; END IF;
 RETURN true;
END;$function$;
REVOKE ALL ON FUNCTION public.issue_store_tv_addon_license(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.issue_store_tv_addon_license(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.set_store_tv_license_status(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.set_store_tv_license_status(uuid,text) TO authenticated;
