CREATE OR REPLACE FUNCTION public.apply_loyalty_reward_to_order(p_order_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE o record; card record; amount_to_apply numeric(10,2):=0; new_discount numeric(10,2); new_fee numeric(10,2);
BEGIN
 SELECT * INTO o FROM public.orders WHERE id=p_order_id FOR UPDATE;
 IF NOT FOUND OR o.customer_account_id IS NULL OR o.status='cancelled' THEN RETURN false; END IF;
 SELECT sc.id AS scratchcard_id,sc.store_id,sc.customer_id,sc.reward_id,sc.status AS card_status,
        r.reward_type,r.title,r.product_id,r.amount,p.name AS product_name,p.price AS product_price,p.sale_type
 INTO card FROM public.loyalty_scratchcards sc
 JOIN public.loyalty_campaign_rewards r ON r.store_id=sc.store_id AND r.id=sc.reward_id
 LEFT JOIN public.products p ON p.store_id=r.store_id AND p.id=r.product_id
 WHERE sc.store_id=o.store_id AND sc.customer_id=o.customer_account_id AND sc.status='revealed'
  AND (r.reward_type<>'free_delivery' OR o.fulfillment='delivery')
  AND (r.reward_type<>'product' OR p.sale_type='unit')
  AND EXISTS(SELECT 1 FROM public.orders paid_order WHERE paid_order.store_id=sc.store_id AND paid_order.id=sc.source_order_id AND paid_order.payment_status='paid' AND paid_order.status<>'cancelled')
  AND NOT EXISTS(SELECT 1 FROM public.loyalty_redemptions rd WHERE rd.store_id=sc.store_id AND rd.scratchcard_id=sc.id)
 ORDER BY sc.awarded_at,sc.id LIMIT 1 FOR UPDATE OF sc SKIP LOCKED;
 IF NOT FOUND THEN RETURN false; END IF;
 new_discount:=coalesce(o.discount,0);new_fee:=coalesce(o.delivery_fee,0);
 IF card.reward_type IN ('discount','cashback') THEN amount_to_apply:=least(card.amount,greatest(coalesce(o.subtotal,0)+new_fee-new_discount,0));new_discount:=new_discount+amount_to_apply;
 ELSIF card.reward_type='free_delivery' THEN amount_to_apply:=new_fee;new_fee:=0;
 ELSIF card.reward_type='product' THEN
  IF card.product_id IS NULL OR card.product_name IS NULL OR card.sale_type<>'unit' THEN RETURN false;END IF;
  IF NOT EXISTS(SELECT 1 FROM public.order_items oi WHERE oi.store_id=o.store_id AND oi.order_id=o.id AND oi.notes='Prêmio da raspadinha — grátis') THEN
   INSERT INTO public.order_items(store_id,order_id,product_id,product_name_snapshot,unit_price,quantity,line_total,notes,quantity_unit) VALUES(o.store_id,o.id,card.product_id,card.product_name,0,1,0,'Prêmio da raspadinha — grátis','unit');
  END IF;amount_to_apply:=coalesce(card.product_price,0);
 END IF;
 INSERT INTO public.loyalty_redemptions(store_id,scratchcard_id,order_id,reward_id,applied_type,amount_applied) VALUES(o.store_id,card.scratchcard_id,o.id,card.reward_id,card.reward_type,amount_to_apply);
 UPDATE public.loyalty_scratchcards SET status='reserved',reserved_order_id=o.id WHERE store_id=o.store_id AND id=card.scratchcard_id AND status='revealed';
 UPDATE public.orders SET discount=new_discount,delivery_fee=new_fee,total=greatest(coalesce(o.subtotal,0)+new_fee-new_discount,0) WHERE store_id=o.store_id AND id=o.id;
 RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.apply_loyalty_reward_to_order(uuid) FROM PUBLIC;
