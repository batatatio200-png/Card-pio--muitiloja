CREATE OR REPLACE FUNCTION public.issue_loyalty_scratchcards_for_paid_order()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE campaign record; prog record; metric_add numeric; eligible integer; next_milestone integer; total_weight bigint; reward_pick bigint; chosen_reward uuid;
BEGIN
  IF NEW.payment_status IS DISTINCT FROM 'paid' OR OLD.payment_status='paid'
     OR NEW.status='cancelled' OR NEW.customer_account_id IS NULL THEN
    RETURN NEW;
  END IF;
  INSERT INTO public.loyalty_processed_orders(store_id,order_id,customer_id)
  VALUES(NEW.store_id,NEW.id,NEW.customer_account_id)
  ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN NEW; END IF;
  FOR campaign IN
    SELECT c.* FROM public.loyalty_campaigns c
    WHERE c.store_id=NEW.store_id AND c.is_active
      AND (c.starts_at IS NULL OR c.starts_at<=now())
      AND (c.ends_at IS NULL OR c.ends_at>now())
      AND EXISTS(SELECT 1 FROM public.loyalty_campaign_rewards r WHERE r.store_id=c.store_id AND r.campaign_id=c.id AND r.is_active)
  LOOP
    IF campaign.goal_type='paid_orders' THEN
      metric_add:=1;
    ELSIF campaign.goal_type='spend_total' THEN
      metric_add:=NEW.subtotal;
    ELSE
      SELECT coalesce(sum(oi.quantity),0) INTO metric_add FROM public.order_items oi
      WHERE oi.store_id=NEW.store_id AND oi.order_id=NEW.id AND oi.product_id=campaign.qualifying_product_id;
    END IF;
    IF metric_add<=0 THEN CONTINUE; END IF;
    INSERT INTO public.loyalty_campaign_progress(store_id,campaign_id,customer_id,metric_value,rewards_earned)
    VALUES(NEW.store_id,campaign.id,NEW.customer_account_id,metric_add,0)
    ON CONFLICT(store_id,campaign_id,customer_id) DO UPDATE
      SET metric_value=public.loyalty_campaign_progress.metric_value+EXCLUDED.metric_value,updated_at=now();
    SELECT * INTO prog FROM public.loyalty_campaign_progress p
      WHERE p.store_id=NEW.store_id AND p.campaign_id=campaign.id AND p.customer_id=NEW.customer_account_id FOR UPDATE;
    eligible:=floor(prog.metric_value/campaign.goal_value)::integer;
    WHILE prog.rewards_earned<eligible LOOP
      SELECT coalesce(sum(r.weight),0) INTO total_weight FROM public.loyalty_campaign_rewards r
        WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active;
      IF total_weight<=0 THEN EXIT; END IF;
      reward_pick:=floor(random()*total_weight)::bigint+1;
      SELECT id INTO chosen_reward FROM (
        SELECT r.id,sum(r.weight) OVER(ORDER BY r.created_at,r.id) AS cumulative_weight
        FROM public.loyalty_campaign_rewards r
        WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active
      ) ranked WHERE cumulative_weight>=reward_pick ORDER BY cumulative_weight LIMIT 1;
      IF chosen_reward IS NULL THEN EXIT; END IF;
      next_milestone:=prog.rewards_earned+1;
      INSERT INTO public.loyalty_scratchcards(store_id,campaign_id,customer_id,source_order_id,reward_id,milestone)
      VALUES(NEW.store_id,campaign.id,NEW.customer_account_id,NEW.id,chosen_reward,next_milestone)
      ON CONFLICT DO NOTHING;
      UPDATE public.loyalty_campaign_progress SET rewards_earned=next_milestone,updated_at=now()
        WHERE store_id=NEW.store_id AND campaign_id=campaign.id AND customer_id=NEW.customer_account_id;
      prog.rewards_earned:=next_milestone;
      chosen_reward:=NULL;
    END LOOP;
  END LOOP;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_loyalty_scratchcards(p_store_slug text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $function$
SELECT coalesce(jsonb_agg(jsonb_build_object(
  'scratchcard_id',sc.id,'campaign_name',c.name,'status',sc.status,
  'reward_type',r.reward_type,'reward_title',r.title,'reward_amount',r.amount,
  'product_id',r.product_id,'milestone',sc.milestone,'awarded_at',sc.awarded_at,
  'revealed_at',sc.revealed_at
) ORDER BY sc.awarded_at DESC),'[]'::jsonb)
FROM public.loyalty_scratchcards sc
JOIN public.loyalty_campaigns c ON c.store_id=sc.store_id AND c.id=sc.campaign_id
JOIN public.loyalty_campaign_rewards r ON r.store_id=sc.store_id AND r.id=sc.reward_id
JOIN public.store_customers cu ON cu.store_id=sc.store_id AND cu.id=sc.customer_id
JOIN public.stores s ON s.id=sc.store_id
WHERE auth.uid() IS NOT NULL AND cu.user_id=auth.uid()
  AND s.slug=lower(trim(p_store_slug)) AND s.is_published=true;
$function$;
REVOKE ALL ON FUNCTION public.get_my_loyalty_scratchcards(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_loyalty_scratchcards(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.reveal_my_loyalty_scratchcard(p_scratchcard_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE result jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre na sua conta para revelar a raspadinha.'; END IF;
  IF NOT EXISTS(
    SELECT 1 FROM public.loyalty_scratchcards sc
    JOIN public.store_customers cu ON cu.store_id=sc.store_id AND cu.id=sc.customer_id
    JOIN public.orders o ON o.store_id=sc.store_id AND o.id=sc.source_order_id
    WHERE sc.id=p_scratchcard_id AND cu.user_id=auth.uid()
      AND sc.status IN ('ready','revealed') AND o.payment_status='paid' AND o.status<>'cancelled'
  ) THEN RAISE EXCEPTION 'Raspadinha indisponível ou não pertence à sua conta.'; END IF;
  UPDATE public.loyalty_scratchcards sc SET status='revealed',revealed_at=coalesce(sc.revealed_at,now())
  WHERE sc.id=p_scratchcard_id AND sc.status IN ('ready','revealed')
    AND EXISTS(SELECT 1 FROM public.store_customers cu WHERE cu.store_id=sc.store_id AND cu.id=sc.customer_id AND cu.user_id=auth.uid());
  SELECT jsonb_build_object('scratchcard_id',sc.id,'campaign_id',sc.campaign_id,'status',sc.status,
    'reward_type',r.reward_type,'reward_title',r.title,'reward_amount',r.amount,'product_id',r.product_id,'milestone',sc.milestone)
  INTO result FROM public.loyalty_scratchcards sc
  JOIN public.loyalty_campaign_rewards r ON r.store_id=sc.store_id AND r.id=sc.reward_id
  WHERE sc.id=p_scratchcard_id;
  RETURN result;
END;
$function$;
REVOKE ALL ON FUNCTION public.reveal_my_loyalty_scratchcard(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.reveal_my_loyalty_scratchcard(uuid) TO authenticated;

DROP POLICY IF EXISTS store_customer_addresses_self_manage ON public.store_customer_addresses;
CREATE POLICY store_customer_addresses_self_manage ON public.store_customer_addresses FOR ALL TO authenticated
USING(EXISTS(SELECT 1 FROM public.store_customers c WHERE c.id=store_customer_addresses.customer_id AND c.store_id=store_customer_addresses.store_id AND c.user_id=auth.uid()))
WITH CHECK(EXISTS(SELECT 1 FROM public.store_customers c WHERE c.id=store_customer_addresses.customer_id AND c.store_id=store_customer_addresses.store_id AND c.user_id=auth.uid()));
