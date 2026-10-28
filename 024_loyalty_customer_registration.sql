CREATE OR REPLACE FUNCTION public.register_store_customer(p_store_slug text,p_full_name text,p_phone text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE sid uuid; cid uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre ou crie uma conta para se cadastrar na loja.'; END IF;
 IF length(trim(coalesce(p_full_name,''))) NOT BETWEEN 1 AND 100 OR length(trim(coalesce(p_phone,''))) NOT BETWEEN 7 AND 30 THEN RAISE EXCEPTION 'Informe nome e telefone válidos.'; END IF;
 SELECT id INTO sid FROM public.stores WHERE slug=lower(trim(p_store_slug)) AND is_published AND approval_status='approved';
 IF sid IS NULL THEN RAISE EXCEPTION 'Loja não encontrada.'; END IF;
 INSERT INTO public.store_customers(store_id,user_id,full_name,phone,email)
 VALUES(sid,auth.uid(),trim(p_full_name),trim(p_phone),lower(auth.jwt()->>'email'))
 ON CONFLICT(store_id,user_id) DO UPDATE SET full_name=EXCLUDED.full_name,phone=EXCLUDED.phone,email=EXCLUDED.email,updated_at=now()
 RETURNING id INTO cid;
 RETURN cid;
END;
$function$;
REVOKE ALL ON FUNCTION public.register_store_customer(text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_store_customer(text,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.save_my_store_customer_address(
 p_store_slug text,p_label text,p_postal_code text,p_street text,p_house_number text,
 p_complement text,p_neighborhood text,p_city text,p_state text,p_is_default boolean
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE sid uuid;cid uuid;aid uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre na sua conta.'; END IF;
 SELECT s.id INTO sid FROM public.stores s WHERE s.slug=lower(trim(p_store_slug)) AND s.is_published AND s.approval_status='approved';
 IF sid IS NULL THEN RAISE EXCEPTION 'Loja não encontrada.'; END IF;
 SELECT id INTO cid FROM public.store_customers WHERE store_id=sid AND user_id=auth.uid();
 IF cid IS NULL THEN RAISE EXCEPTION 'Complete seu cadastro de cliente primeiro.'; END IF;
 IF coalesce(p_is_default,false) THEN UPDATE public.store_customer_addresses SET is_default=false WHERE store_id=sid AND customer_id=cid; END IF;
 INSERT INTO public.store_customer_addresses(store_id,customer_id,label,postal_code,street,house_number,complement,neighborhood,city,state,is_default)
 VALUES(sid,cid,coalesce(nullif(trim(p_label),''),'Casa'),nullif(regexp_replace(coalesce(p_postal_code,''),'[^0-9]','','g'),''),nullif(trim(coalesce(p_street,'')),''),nullif(trim(coalesce(p_house_number,'')),''),nullif(trim(coalesce(p_complement,'')),''),nullif(trim(coalesce(p_neighborhood,'')),''),nullif(trim(coalesce(p_city,'')),''),nullif(upper(trim(coalesce(p_state,''))),''),coalesce(p_is_default,false)) RETURNING id INTO aid;
 RETURN aid;
END;
$function$;
REVOKE ALL ON FUNCTION public.save_my_store_customer_address(text,text,text,text,text,text,text,text,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_my_store_customer_address(text,text,text,text,text,text,text,text,text,boolean) TO authenticated;
