CREATE OR REPLACE FUNCTION public.get_store_tv_terminal_content(p_terminal_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE v_store_id uuid; v_slug text;
BEGIN
 SELECT t.store_id,s.slug INTO v_store_id,v_slug
 FROM public.store_tv_terminals t
 JOIN public.stores s ON s.id=t.store_id
 JOIN public.store_tv_licenses l ON l.id=t.license_id AND l.store_id=t.store_id AND l.status='active'
 WHERE t.id=p_terminal_id AND t.is_active=true AND t.paired_at IS NOT NULL
   AND s.is_published=true AND s.approval_status='approved';
 IF v_store_id IS NULL THEN RETURN NULL; END IF;
 UPDATE public.store_tv_terminals SET last_seen_at=now() WHERE id=p_terminal_id;
 RETURN jsonb_build_object('store_slug',v_slug,'store_id',v_store_id);
END;$function$;
REVOKE ALL ON FUNCTION public.get_store_tv_terminal_content(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_store_tv_terminal_content(uuid) TO anon,authenticated;
