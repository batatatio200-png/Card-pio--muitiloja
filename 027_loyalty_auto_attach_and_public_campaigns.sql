CREATE OR REPLACE FUNCTION public.get_public_loyalty_campaigns(p_store_slug text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $function$
SELECT coalesce(jsonb_agg(jsonb_build_object('name',c.name,'description',c.description,'goal_type',c.goal_type,
 'goal_value',c.goal_value,'product_name',p.name) ORDER BY c.created_at),'[]'::jsonb)
FROM public.loyalty_campaigns c JOIN public.stores s ON s.id=c.store_id
LEFT JOIN public.products p ON p.store_id=c.store_id AND p.id=c.qualifying_product_id
WHERE s.slug=lower(trim(p_store_slug)) AND s.is_published AND s.approval_status='approved'
 AND c.is_active AND (c.starts_at IS NULL OR c.starts_at<=now()) AND (c.ends_at IS NULL OR c.ends_at>now());
$function$;
REVOKE ALL ON FUNCTION public.get_public_loyalty_campaigns(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_loyalty_campaigns(text) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.attach_store_customer_to_order()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_customer uuid;
BEGIN
  IF auth.uid() IS NOT NULL THEN
    SELECT c.id INTO v_customer FROM public.store_customers c
      WHERE c.store_id=NEW.store_id AND c.user_id=auth.uid();
    IF v_customer IS NOT NULL THEN NEW.customer_account_id:=v_customer; RETURN NEW; END IF;
  END IF;
  SELECT c.id INTO v_customer FROM public.store_customers c
    WHERE c.store_id=NEW.store_id
      AND c.phone_normalized=regexp_replace(coalesce(NEW.customer_phone,''),'[^0-9]','','g')
    ORDER BY c.created_at LIMIT 1;
  NEW.customer_account_id:=v_customer;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS orders_attach_store_customer ON public.orders;
CREATE TRIGGER orders_attach_store_customer BEFORE INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.attach_store_customer_to_order();
