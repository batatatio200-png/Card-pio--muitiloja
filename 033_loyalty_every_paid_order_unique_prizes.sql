ALTER TABLE public.loyalty_campaigns
  ADD COLUMN IF NOT EXISTS trigger_mode text NOT NULL DEFAULT 'goal';
ALTER TABLE public.loyalty_campaigns
  DROP CONSTRAINT IF EXISTS loyalty_campaigns_trigger_mode_check;
ALTER TABLE public.loyalty_campaigns
  ADD CONSTRAINT loyalty_campaigns_trigger_mode_check
  CHECK (trigger_mode IN ('goal','every_paid_order'));

CREATE OR REPLACE FUNCTION public.create_loyalty_campaign_with_rewards(
 p_store_id uuid,p_name text,p_description text,p_goal_type text,p_goal_value numeric,
 p_qualifying_product_id uuid,p_rewards jsonb,p_trigger_mode text DEFAULT 'goal'
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE campaign_id uuid; reward jsonb; n integer:=0; has_free_delivery boolean:=false;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Sem permissão para configurar campanhas.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.approval_status='approved') THEN RAISE EXCEPTION 'Loja não aprovada.'; END IF;
 IF p_trigger_mode NOT IN ('goal','every_paid_order') THEN RAISE EXCEPTION 'Gatilho inválido.'; END IF;
 IF p_goal_type NOT IN ('paid_orders','spend_total','product_quantity') OR p_goal_value<=0 THEN RAISE EXCEPTION 'Meta de campanha inválida.'; END IF;
 IF p_goal_type='product_quantity' AND NOT EXISTS(SELECT 1 FROM public.products p WHERE p.id=p_qualifying_product_id AND p.store_id=p_store_id) THEN RAISE EXCEPTION 'Produto da meta não pertence à loja.'; END IF;
 IF jsonb_typeof(p_rewards)<>'array' OR jsonb_array_length(p_rewards)>20 OR (jsonb_array_length(p_rewards)<1 AND p_trigger_mode<>'every_paid_order') THEN RAISE EXCEPTION 'Cadastre prêmios para a campanha.'; END IF;
 INSERT INTO public.loyalty_campaigns(store_id,name,description,goal_type,goal_value,qualifying_product_id,is_active,trigger_mode)
 VALUES(p_store_id,trim(p_name),coalesce(p_description,''),p_goal_type,p_goal_value,p_qualifying_product_id,false,p_trigger_mode)
 RETURNING id INTO campaign_id;
 IF p_trigger_mode='every_paid_order' THEN
  INSERT INTO public.loyalty_campaign_rewards(store_id,campaign_id,reward_type,title,amount,weight,is_active)
  VALUES(p_store_id,campaign_id,'free_delivery','Frete grátis no próximo pedido',0,1,true);
 END IF;
 FOR reward IN SELECT value FROM jsonb_array_elements(p_rewards) LOOP
  n:=n+1;
  IF reward->>'type' NOT IN ('product','cashback','discount','free_delivery') THEN RAISE EXCEPTION 'Tipo de prêmio inválido.'; END IF;
  IF reward->>'type'='free_delivery' THEN has_free_delivery:=true; END IF;
  IF reward->>'type'='product' AND NOT EXISTS(SELECT 1 FROM public.products p WHERE p.id=(reward->>'product_id')::uuid AND p.store_id=p_store_id AND p.sale_type='unit') THEN RAISE EXCEPTION 'Produto do prêmio precisa pertencer à loja e ser vendido por unidade.'; END IF;
  INSERT INTO public.loyalty_campaign_rewards(store_id,campaign_id,reward_type,title,product_id,amount,weight,is_active)
  VALUES(p_store_id,campaign_id,reward->>'type',trim(reward->>'title'),nullif(reward->>'product_id','')::uuid,
   coalesce(nullif(reward->>'amount','')::numeric,0),coalesce(nullif(reward->>'weight','')::integer,1),true);
 END LOOP;
 IF p_trigger_mode='every_paid_order' AND has_free_delivery THEN
  -- The built-in first prize is present once only; remove any duplicate free-delivery entries from the submitted list.
  DELETE FROM public.loyalty_campaign_rewards r WHERE r.store_id=p_store_id AND r.campaign_id=campaign_id
   AND r.reward_type='free_delivery' AND r.title<>'Frete grátis no próximo pedido';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM public.loyalty_campaign_rewards r WHERE r.store_id=p_store_id AND r.campaign_id=campaign_id AND r.is_active) THEN RAISE EXCEPTION 'A campanha precisa ter prêmios.'; END IF;
 RETURN campaign_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.create_loyalty_campaign_with_rewards(uuid,text,text,text,numeric,uuid,jsonb,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_loyalty_campaign_with_rewards(uuid,text,text,text,numeric,uuid,jsonb,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.issue_loyalty_scratchcards_for_paid_order()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE campaign record; prog record; metric_add numeric; eligible integer; next_milestone integer; total_weight bigint; reward_pick bigint; chosen_reward uuid;
BEGIN
 IF NEW.payment_status IS DISTINCT FROM 'paid' OR OLD.payment_status='paid' OR NEW.status='cancelled' OR NEW.customer_account_id IS NULL THEN RETURN NEW; END IF;
 INSERT INTO public.loyalty_processed_orders(store_id,order_id,customer_id) VALUES(NEW.store_id,NEW.id,NEW.customer_account_id) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN NEW; END IF;
 FOR campaign IN SELECT c.* FROM public.loyalty_campaigns c WHERE c.store_id=NEW.store_id AND c.is_active
   AND (c.starts_at IS NULL OR c.starts_at<=now()) AND (c.ends_at IS NULL OR c.ends_at>now())
   AND EXISTS(SELECT 1 FROM public.loyalty_campaign_rewards r WHERE r.store_id=c.store_id AND r.campaign_id=c.id AND r.is_active)
 LOOP
  IF campaign.trigger_mode='every_paid_order' THEN
   SELECT coalesce(sum(r.weight),0) INTO total_weight FROM public.loyalty_campaign_rewards r
   WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active
     AND NOT EXISTS(SELECT 1 FROM public.loyalty_scratchcards previous WHERE previous.store_id=r.store_id AND previous.campaign_id=r.campaign_id AND previous.customer_id=NEW.customer_account_id AND previous.reward_id=r.id);
   IF total_weight<=0 THEN CONTINUE; END IF;
   IF NOT EXISTS(SELECT 1 FROM public.loyalty_scratchcards previous JOIN public.loyalty_campaign_rewards oldr ON oldr.store_id=previous.store_id AND oldr.id=previous.reward_id WHERE previous.store_id=NEW.store_id AND previous.campaign_id=campaign.id AND previous.customer_id=NEW.customer_account_id AND oldr.reward_type='free_delivery') THEN
    SELECT id INTO chosen_reward FROM public.loyalty_campaign_rewards WHERE store_id=NEW.store_id AND campaign_id=campaign.id AND is_active AND reward_type='free_delivery' AND NOT EXISTS(SELECT 1 FROM public.loyalty_scratchcards previous WHERE previous.store_id=NEW.store_id AND previous.campaign_id=campaign.id AND previous.customer_id=NEW.customer_account_id AND previous.reward_id=loyalty_campaign_rewards.id) ORDER BY created_at,id LIMIT 1;
   END IF;
   IF chosen_reward IS NULL THEN
    reward_pick:=floor(random()*total_weight)::bigint+1;
    SELECT id INTO chosen_reward FROM (
     SELECT r.id,sum(r.weight) OVER(ORDER BY r.created_at,r.id) cumulative_weight
     FROM public.loyalty_campaign_rewards r WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active
      AND NOT EXISTS(SELECT 1 FROM public.loyalty_scratchcards previous WHERE previous.store_id=r.store_id AND previous.campaign_id=r.campaign_id AND previous.customer_id=NEW.customer_account_id AND previous.reward_id=r.id)
    ) pool WHERE cumulative_weight>=reward_pick ORDER BY cumulative_weight LIMIT 1;
   END IF;
   IF chosen_reward IS NOT NULL THEN
    SELECT count(*)+1 INTO next_milestone FROM public.loyalty_scratchcards WHERE store_id=NEW.store_id AND campaign_id=campaign.id AND customer_id=NEW.customer_account_id;
    INSERT INTO public.loyalty_scratchcards(store_id,campaign_id,customer_id,source_order_id,reward_id,milestone) VALUES(NEW.store_id,campaign.id,NEW.customer_account_id,NEW.id,chosen_reward,next_milestone) ON CONFLICT DO NOTHING;
    chosen_reward:=NULL;
   END IF;
   CONTINUE;
  END IF;
  IF campaign.goal_type='paid_orders' THEN metric_add:=1; ELSIF campaign.goal_type='spend_total' THEN metric_add:=NEW.subtotal;
  ELSE SELECT coalesce(sum(oi.quantity),0) INTO metric_add FROM public.order_items oi WHERE oi.store_id=NEW.store_id AND oi.order_id=NEW.id AND oi.product_id=campaign.qualifying_product_id; END IF;
  IF metric_add<=0 THEN CONTINUE; END IF;
  INSERT INTO public.loyalty_campaign_progress(store_id,campaign_id,customer_id,metric_value,rewards_earned) VALUES(NEW.store_id,campaign.id,NEW.customer_account_id,metric_add,0)
  ON CONFLICT(store_id,campaign_id,customer_id) DO UPDATE SET metric_value=public.loyalty_campaign_progress.metric_value+EXCLUDED.metric_value,updated_at=now();
  SELECT * INTO prog FROM public.loyalty_campaign_progress WHERE store_id=NEW.store_id AND campaign_id=campaign.id AND customer_id=NEW.customer_account_id FOR UPDATE;
  eligible:=floor(prog.metric_value/campaign.goal_value)::integer;
  WHILE prog.rewards_earned<eligible LOOP
   SELECT coalesce(sum(r.weight),0) INTO total_weight FROM public.loyalty_campaign_rewards r WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active;
   IF total_weight<=0 THEN EXIT; END IF;
   reward_pick:=floor(random()*total_weight)::bigint+1;
   SELECT id INTO chosen_reward FROM (SELECT r.id,sum(r.weight) OVER(ORDER BY r.created_at,r.id) cumulative_weight FROM public.loyalty_campaign_rewards r WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active) pool WHERE cumulative_weight>=reward_pick ORDER BY cumulative_weight LIMIT 1;
   IF chosen_reward IS NULL THEN EXIT; END IF;
   next_milestone:=prog.rewards_earned+1;
   INSERT INTO public.loyalty_scratchcards(store_id,campaign_id,customer_id,source_order_id,reward_id,milestone) VALUES(NEW.store_id,campaign.id,NEW.customer_account_id,NEW.id,chosen_reward,next_milestone) ON CONFLICT DO NOTHING;
   UPDATE public.loyalty_campaign_progress SET rewards_earned=next_milestone,updated_at=now() WHERE store_id=NEW.store_id AND campaign_id=campaign.id AND customer_id=NEW.customer_account_id;
   prog.rewards_earned:=next_milestone;chosen_reward:=NULL;
  END LOOP;
 END LOOP;
 RETURN NEW;
END;
$function$;
