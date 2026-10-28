ALTER TABLE public.loyalty_scratchcards ADD CONSTRAINT loyalty_scratchcards_store_id_key UNIQUE(store_id,id);
CREATE TABLE IF NOT EXISTS public.loyalty_redemptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL,
  scratchcard_id uuid NOT NULL,
  order_id uuid NOT NULL,
  reward_id uuid NOT NULL,
  applied_type text NOT NULL CHECK(applied_type IN ('product','cashback','discount','free_delivery')),
  amount_applied numeric(10,2) NOT NULL DEFAULT 0,
  status text NOT NULL DEFAULT 'applied' CHECK(status IN ('applied','reversed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT loyalty_redemption_card_fk FOREIGN KEY(store_id,scratchcard_id)
    REFERENCES public.loyalty_scratchcards(store_id,id),
  CONSTRAINT loyalty_redemption_reward_fk FOREIGN KEY(store_id,reward_id)
    REFERENCES public.loyalty_campaign_rewards(store_id,id),
  CONSTRAINT loyalty_redemption_order_fk FOREIGN KEY(store_id,order_id)
    REFERENCES public.orders(store_id,id) ON DELETE CASCADE,
  UNIQUE(store_id,scratchcard_id),
  UNIQUE(store_id,order_id)
);
ALTER TABLE public.loyalty_redemptions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS loyalty_redemptions_customer_read ON public.loyalty_redemptions;
CREATE POLICY loyalty_redemptions_customer_read ON public.loyalty_redemptions FOR SELECT TO authenticated
USING(EXISTS(SELECT 1 FROM public.orders o JOIN public.store_customers c ON c.store_id=o.store_id AND c.id=o.customer_account_id
 WHERE o.store_id=loyalty_redemptions.store_id AND o.id=loyalty_redemptions.order_id AND c.user_id=auth.uid()));
DROP POLICY IF EXISTS loyalty_redemptions_admin_read ON public.loyalty_redemptions;
CREATE POLICY loyalty_redemptions_admin_read ON public.loyalty_redemptions FOR SELECT TO authenticated
USING(public.is_store_admin(store_id));
GRANT SELECT ON public.loyalty_redemptions TO authenticated;
REVOKE ALL ON public.loyalty_redemptions FROM PUBLIC,anon;

CREATE OR REPLACE FUNCTION public.apply_next_order_loyalty_reward()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE card record; amount_to_apply numeric(10,2):=0; new_discount numeric(10,2); new_fee numeric(10,2); reward_name text;
BEGIN
 IF NEW.customer_account_id IS NULL OR NEW.status='cancelled' THEN RETURN NEW; END IF;
 SELECT sc.id AS scratchcard_id,sc.store_id,sc.customer_id,sc.reward_id,sc.status AS card_status,
        r.reward_type,r.title,r.product_id,r.amount,p.name AS product_name,p.price AS product_price,p.sale_type
 INTO card
 FROM public.loyalty_scratchcards sc
 JOIN public.loyalty_campaign_rewards r ON r.store_id=sc.store_id AND r.id=sc.reward_id
 LEFT JOIN public.products p ON p.store_id=r.store_id AND p.id=r.product_id
 WHERE sc.store_id=NEW.store_id AND sc.customer_id=NEW.customer_account_id
   AND sc.status='revealed'
   AND EXISTS(SELECT 1 FROM public.orders paid_order WHERE paid_order.store_id=sc.store_id
      AND paid_order.id=sc.source_order_id AND paid_order.payment_status='paid' AND paid_order.status<>'cancelled')
   AND NOT EXISTS(SELECT 1 FROM public.loyalty_redemptions rd WHERE rd.store_id=sc.store_id AND rd.scratchcard_id=sc.id)
 ORDER BY sc.awarded_at,sc.id LIMIT 1 FOR UPDATE OF sc SKIP LOCKED;
 IF NOT FOUND THEN RETURN NEW; END IF;
 new_discount:=coalesce(NEW.discount,0);
 new_fee:=coalesce(NEW.delivery_fee,0);
 IF card.reward_type='discount' THEN
   amount_to_apply:=least(card.amount,greatest(coalesce(NEW.subtotal,0)+new_fee-new_discount,0));
   new_discount:=new_discount+amount_to_apply;
 ELSIF card.reward_type='cashback' THEN
   -- Cashback is applied as a discount on this next order.
   amount_to_apply:=least(card.amount,greatest(coalesce(NEW.subtotal,0)+new_fee-new_discount,0));
   new_discount:=new_discount+amount_to_apply;
 ELSIF card.reward_type='free_delivery' THEN
   IF NEW.fulfillment='delivery' THEN amount_to_apply:=new_fee;new_fee:=0; END IF;
 ELSIF card.reward_type='product' THEN
   IF card.product_id IS NULL OR card.product_name IS NULL THEN RETURN NEW; END IF;
   INSERT INTO public.order_items(store_id,order_id,product_id,product_name_snapshot,unit_price,quantity,line_total,notes,quantity_unit)
   VALUES(NEW.store_id,NEW.id,card.product_id,card.product_name,0,1,0,'Prêmio da raspadinha — grátis','unit');
   amount_to_apply:=coalesce(card.product_price,0);
 END IF;
 INSERT INTO public.loyalty_redemptions(store_id,scratchcard_id,order_id,reward_id,applied_type,amount_applied)
 VALUES(NEW.store_id,card.scratchcard_id,NEW.id,card.reward_id,card.reward_type,amount_to_apply);
 UPDATE public.loyalty_scratchcards SET status='reserved',reserved_order_id=NEW.id
 WHERE store_id=NEW.store_id AND id=card.scratchcard_id AND status='revealed';
 UPDATE public.orders SET discount=new_discount,delivery_fee=new_fee,
   total=greatest(coalesce(NEW.subtotal,0)+new_fee-new_discount,0)
 WHERE store_id=NEW.store_id AND id=NEW.id;
 RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS orders_apply_next_order_loyalty_reward ON public.orders;
CREATE TRIGGER orders_apply_next_order_loyalty_reward AFTER INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.apply_next_order_loyalty_reward();

CREATE OR REPLACE FUNCTION public.finalize_loyalty_redemption_on_payment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
 IF NEW.payment_status='paid' AND OLD.payment_status IS DISTINCT FROM 'paid' THEN
   UPDATE public.loyalty_redemptions SET status='applied'
   WHERE store_id=NEW.store_id AND order_id=NEW.id AND status='applied';
   UPDATE public.loyalty_scratchcards sc SET status='redeemed',redeemed_at=now()
   FROM public.loyalty_redemptions rd
   WHERE rd.store_id=NEW.store_id AND rd.order_id=NEW.id AND rd.scratchcard_id=sc.id
     AND rd.store_id=sc.store_id AND sc.status='reserved';
 END IF;
 IF NEW.payment_status IN ('failed','refunded') AND OLD.payment_status IS DISTINCT FROM NEW.payment_status THEN
   UPDATE public.loyalty_scratchcards sc SET status='revealed',reserved_order_id=NULL
   FROM public.loyalty_redemptions rd
   WHERE rd.store_id=NEW.store_id AND rd.order_id=NEW.id AND rd.scratchcard_id=sc.id
     AND rd.store_id=sc.store_id AND sc.status='reserved';
   UPDATE public.loyalty_redemptions SET status='reversed'
   WHERE store_id=NEW.store_id AND order_id=NEW.id AND status='applied';
 END IF;
 RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS orders_finalize_loyalty_redemption ON public.orders;
CREATE TRIGGER orders_finalize_loyalty_redemption AFTER UPDATE OF payment_status ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.finalize_loyalty_redemption_on_payment();

CREATE OR REPLACE FUNCTION public.get_order_loyalty_prize(p_tracking_token uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $function$
SELECT coalesce(jsonb_agg(jsonb_build_object('type',rd.applied_type,'amount',rd.amount_applied,
 'title',r.title,'order_id',o.id,'order_number',o.order_number) ORDER BY rd.created_at),'[]'::jsonb)
FROM public.orders o JOIN public.loyalty_redemptions rd ON rd.store_id=o.store_id AND rd.order_id=o.id
JOIN public.loyalty_campaign_rewards r ON r.store_id=rd.store_id AND r.id=rd.reward_id
WHERE o.tracking_token=p_tracking_token AND rd.status='applied';
$function$;
REVOKE ALL ON FUNCTION public.get_order_loyalty_prize(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_order_loyalty_prize(uuid) TO anon,authenticated;
