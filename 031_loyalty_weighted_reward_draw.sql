CREATE OR REPLACE FUNCTION public.issue_loyalty_scratchcards_for_paid_order()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE campaign record; prog record; metric_add numeric; eligible integer; next_milestone integer; total_weight bigint; reward_pick bigint; chosen_reward uuid;
BEGIN
  IF NEW.payment_status IS DISTINCT FROM 'paid' OR OLD.payment_status='paid'
     OR NEW.status='cancelled' OR NEW.customer_account_id IS NULL THEN RETURN NEW; END IF;
  INSERT INTO public.loyalty_processed_orders(store_id,order_id,customer_id) VALUES(NEW.store_id,NEW.id,NEW.customer_account_id) ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN NEW; END IF;
  FOR campaign IN SELECT c.* FROM public.loyalty_campaigns c
    WHERE c.store_id=NEW.store_id AND c.is_active AND (c.starts_at IS NULL OR c.starts_at<=now()) AND (c.ends_at IS NULL OR c.ends_at>now())
    AND EXISTS(SELECT 1 FROM public.loyalty_campaign_rewards r WHERE r.store_id=c.store_id AND r.campaign_id=c.id AND r.is_active)
  LOOP
    IF campaign.goal_type='paid_orders' THEN metric_add:=1;
    ELSIF campaign.goal_type='spend_total' THEN metric_add:=NEW.subtotal;
    ELSE SELECT coalesce(sum(oi.quantity),0) INTO metric_add FROM public.order_items oi WHERE oi.store_id=NEW.store_id AND oi.order_id=NEW.id AND oi.product_id=campaign.qualifying_product_id;
    END IF;
    IF metric_add<=0 THEN CONTINUE; END IF;
    INSERT INTO public.loyalty_campaign_progress(store_id,campaign_id,customer_id,metric_value,rewards_earned)
    VALUES(NEW.store_id,campaign.id,NEW.customer_account_id,metric_add,0)
    ON CONFLICT(store_id,campaign_id,customer_id) DO UPDATE SET metric_value=public.loyalty_campaign_progress.metric_value+EXCLUDED.metric_value,updated_at=now();
    SELECT * INTO prog FROM public.loyalty_campaign_progress WHERE store_id=NEW.store_id AND campaign_id=campaign.id AND customer_id=NEW.customer_account_id FOR UPDATE;
    eligible:=floor(prog.metric_value/campaign.goal_value)::integer;
    WHILE prog.rewards_earned<eligible LOOP
      SELECT coalesce(sum(r.weight),0) INTO total_weight FROM public.loyalty_campaign_rewards r WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active;
      IF total_weight<=0 THEN EXIT; END IF;
      reward_pick:=floor(random()*total_weight)::bigint+1;
      SELECT id INTO chosen_reward FROM (
        SELECT r.id,sum(r.weight) OVER(ORDER BY r.created_at,r.id) AS cumulative_weight
        FROM public.loyalty_campaign_rewards r WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active
      ) ranked WHERE cumulative_weight>=reward_pick ORDER BY cumulative_weight LIMIT 1;
      IF chosen_reward IS NULL THEN EXIT; END IF;
      next_milestone:=prog.rewards_earned+1;
      INSERT INTO public.loyalty_scratchcards(store_id,campaign_id,customer_id,source_order_id,reward_id,milestone)
      VALUES(NEW.store_id,campaign.id,NEW.customer_account_id,NEW.id,chosen_reward,next_milestone) ON CONFLICT DO NOTHING;
      UPDATE public.loyalty_campaign_progress SET rewards_earned=next_milestone,updated_at=now() WHERE store_id=NEW.store_id AND campaign_id=campaign.id AND customer_id=NEW.customer_account_id;
      prog.rewards_earned:=next_milestone;chosen_reward:=NULL;
    END LOOP;
  END LOOP;
  RETURN NEW;
END;
$function$;
