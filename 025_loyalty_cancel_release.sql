CREATE OR REPLACE FUNCTION public.release_loyalty_reward_on_unpaid_cancel()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
 IF NEW.status='cancelled' AND OLD.status IS DISTINCT FROM 'cancelled' AND NEW.payment_status<>'paid' THEN
   UPDATE public.loyalty_scratchcards sc SET status='revealed',reserved_order_id=NULL
   FROM public.loyalty_redemptions rd
   WHERE rd.store_id=NEW.store_id AND rd.order_id=NEW.id AND rd.scratchcard_id=sc.id
     AND sc.store_id=rd.store_id AND sc.status='reserved' AND rd.status='applied';
   UPDATE public.loyalty_redemptions SET status='reversed'
   WHERE store_id=NEW.store_id AND order_id=NEW.id AND status='applied';
 END IF;
 RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS orders_release_loyalty_reward_cancel ON public.orders;
CREATE TRIGGER orders_release_loyalty_reward_cancel AFTER UPDATE OF status ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.release_loyalty_reward_on_unpaid_cancel();
