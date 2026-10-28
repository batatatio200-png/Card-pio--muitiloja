CREATE OR REPLACE FUNCTION public.attach_store_customer_to_order()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
  NEW.customer_account_id:=NULL;
  IF auth.uid() IS NOT NULL THEN
    SELECT c.id INTO NEW.customer_account_id FROM public.store_customers c
    WHERE c.store_id=NEW.store_id AND c.user_id=auth.uid();
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS orders_attach_store_customer ON public.orders;
CREATE TRIGGER orders_attach_store_customer BEFORE INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.attach_store_customer_to_order();

CREATE OR REPLACE FUNCTION public.get_my_loyalty_status(p_store_slug text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $function$
SELECT coalesce(jsonb_agg(jsonb_build_object(
 'campaign_id',c.id,'campaign_name',c.name,'description',c.description,
 'goal_type',c.goal_type,'goal_value',c.goal_value,'progress',coalesce(p.metric_value,0),
 'rewards_earned',coalesce(p.rewards_earned,0),
 'scratchcards_ready',(SELECT count(*) FROM public.loyalty_scratchcards sc WHERE sc.store_id=c.store_id AND sc.campaign_id=c.id AND sc.customer_id=cu.id AND sc.status='ready'),
 'scratchcards_revealed',(SELECT count(*) FROM public.loyalty_scratchcards sc WHERE sc.store_id=c.store_id AND sc.campaign_id=c.id AND sc.customer_id=cu.id AND sc.status='revealed')
) ORDER BY c.created_at),'[]'::jsonb)
FROM public.store_customers cu
JOIN public.stores s ON s.id=cu.store_id
JOIN public.loyalty_campaigns c ON c.store_id=cu.store_id AND c.is_active
LEFT JOIN public.loyalty_campaign_progress p ON p.store_id=c.store_id AND p.campaign_id=c.id AND p.customer_id=cu.id
WHERE auth.uid() IS NOT NULL AND cu.user_id=auth.uid() AND s.slug=lower(trim(p_store_slug))
 AND s.is_published AND s.approval_status='approved'
 AND (c.starts_at IS NULL OR c.starts_at<=now()) AND (c.ends_at IS NULL OR c.ends_at>now());
$function$;
REVOKE ALL ON FUNCTION public.get_my_loyalty_status(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_loyalty_status(text) TO authenticated;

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
 SELECT id INTO aid FROM public.store_customer_addresses
  WHERE store_id=sid AND customer_id=cid AND postal_code=nullif(regexp_replace(coalesce(p_postal_code,''),'[^0-9]','','g'),'')
   AND coalesce(street,'')=coalesce(nullif(trim(coalesce(p_street,'')),''),'')
   AND coalesce(house_number,'')=coalesce(nullif(trim(coalesce(p_house_number,'')),''),'')
  ORDER BY is_default DESC,created_at LIMIT 1;
 IF aid IS NOT NULL THEN
  UPDATE public.store_customer_addresses SET label=coalesce(nullif(trim(p_label),''),'Casa'),
   complement=nullif(trim(coalesce(p_complement,'')),''),neighborhood=nullif(trim(coalesce(p_neighborhood,'')),''),
   city=nullif(trim(coalesce(p_city,'')),''),state=nullif(upper(trim(coalesce(p_state,''))),''),
   is_default=coalesce(p_is_default,false)
   WHERE store_id=sid AND customer_id=cid AND id=aid;
 ELSE
  INSERT INTO public.store_customer_addresses(store_id,customer_id,label,postal_code,street,house_number,complement,neighborhood,city,state,is_default)
  VALUES(sid,cid,coalesce(nullif(trim(p_label),''),'Casa'),nullif(regexp_replace(coalesce(p_postal_code,''),'[^0-9]','','g'),''),nullif(trim(coalesce(p_street,'')),''),nullif(trim(coalesce(p_house_number,'')),''),nullif(trim(coalesce(p_complement,'')),''),nullif(trim(coalesce(p_neighborhood,'')),''),nullif(trim(coalesce(p_city,'')),''),nullif(upper(trim(coalesce(p_state,''))),''),coalesce(p_is_default,false)) RETURNING id INTO aid;
 END IF;
 IF coalesce(p_is_default,false) THEN UPDATE public.store_customer_addresses SET is_default=false WHERE store_id=sid AND customer_id=cid AND id<>aid; END IF;
 RETURN aid;
END;
$function$;
REVOKE ALL ON FUNCTION public.save_my_store_customer_address(text,text,text,text,text,text,text,text,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_my_store_customer_address(text,text,text,text,text,text,text,text,text,boolean) TO authenticated;
