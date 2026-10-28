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
   PERFORM pg_advisory_xact_lock(hashtextextended(NEW.store_id::text||':'||NEW.customer_account_id::text||':'||campaign.id::text,0));
   SELECT coalesce(sum(r.weight),0) INTO total_weight FROM public.loyalty_campaign_rewards r
   WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active
     AND (r.reward_type<>'free_delivery' OR NOT EXISTS(SELECT 1 FROM public.loyalty_scratchcards previous JOIN public.loyalty_campaign_rewards oldr ON oldr.store_id=previous.store_id AND oldr.id=previous.reward_id WHERE previous.store_id=r.store_id AND previous.campaign_id=r.campaign_id AND previous.customer_id=NEW.customer_account_id AND oldr.reward_type='free_delivery'))
     AND NOT EXISTS(SELECT 1 FROM public.loyalty_scratchcards previous JOIN public.loyalty_campaign_rewards oldr ON oldr.store_id=previous.store_id AND oldr.id=previous.reward_id WHERE previous.store_id=r.store_id AND previous.campaign_id=r.campaign_id AND previous.customer_id=NEW.customer_account_id AND oldr.reward_type=r.reward_type AND oldr.product_id IS NOT DISTINCT FROM r.product_id AND oldr.amount=r.amount);
   IF total_weight<=0 THEN CONTINUE; END IF;
   IF NOT EXISTS(SELECT 1 FROM public.loyalty_scratchcards previous JOIN public.loyalty_campaign_rewards oldr ON oldr.store_id=previous.store_id AND oldr.id=previous.reward_id WHERE previous.store_id=NEW.store_id AND previous.campaign_id=campaign.id AND previous.customer_id=NEW.customer_account_id AND oldr.reward_type='free_delivery') THEN
    SELECT id INTO chosen_reward FROM public.loyalty_campaign_rewards WHERE store_id=NEW.store_id AND campaign_id=campaign.id AND is_active AND reward_type='free_delivery' AND NOT EXISTS(SELECT 1 FROM public.loyalty_scratchcards previous WHERE previous.store_id=NEW.store_id AND previous.campaign_id=campaign.id AND previous.customer_id=NEW.customer_account_id AND previous.reward_id=loyalty_campaign_rewards.id) ORDER BY created_at,id LIMIT 1;
   END IF;
   IF chosen_reward IS NULL THEN
    reward_pick:=floor(random()*total_weight)::bigint+1;
    SELECT id INTO chosen_reward FROM (
     SELECT r.id,sum(r.weight) OVER(ORDER BY r.created_at,r.id) cumulative_weight
     FROM public.loyalty_campaign_rewards r WHERE r.store_id=NEW.store_id AND r.campaign_id=campaign.id AND r.is_active
      AND (r.reward_type<>'free_delivery' OR NOT EXISTS(SELECT 1 FROM public.loyalty_scratchcards previous JOIN public.loyalty_campaign_rewards oldr ON oldr.store_id=previous.store_id AND oldr.id=previous.reward_id WHERE previous.store_id=r.store_id AND previous.campaign_id=r.campaign_id AND previous.customer_id=NEW.customer_account_id AND oldr.reward_type='free_delivery'))
     AND NOT EXISTS(SELECT 1 FROM public.loyalty_scratchcards previous JOIN public.loyalty_campaign_rewards oldr ON oldr.store_id=previous.store_id AND oldr.id=previous.reward_id WHERE previous.store_id=r.store_id AND previous.campaign_id=r.campaign_id AND previous.customer_id=NEW.customer_account_id AND oldr.reward_type=r.reward_type AND oldr.product_id IS NOT DISTINCT FROM r.product_id AND oldr.amount=r.amount)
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
CREATE OR REPLACE FUNCTION public.get_store_loyalty_overview(p_store_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Sem permissão para ver campanhas.'; END IF;
 RETURN jsonb_build_object(
  'campaigns',coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'description',c.description,'goal_type',c.goal_type,'goal_value',c.goal_value,'qualifying_product_id',c.qualifying_product_id,'trigger_mode',c.trigger_mode,'is_active',c.is_active,'rewards',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',r.id,'type',r.reward_type,'title',r.title,'amount',r.amount,'weight',r.weight,'product_id',r.product_id) ORDER BY r.created_at),'[]'::jsonb) FROM public.loyalty_campaign_rewards r WHERE r.store_id=p_store_id AND r.campaign_id=c.id)) ORDER BY c.created_at DESC) FROM public.loyalty_campaigns c WHERE c.store_id=p_store_id),'[]'::jsonb),
  'customers',coalesce((SELECT jsonb_agg(jsonb_build_object('id',cu.id,'name',cu.full_name,'phone',cu.phone,'email',cu.email,'campaigns',(SELECT coalesce(jsonb_agg(jsonb_build_object('campaign',c.name,'progress',p.metric_value,'goal',c.goal_value,'earned',p.rewards_earned) ORDER BY c.name),'[]'::jsonb) FROM public.loyalty_campaign_progress p JOIN public.loyalty_campaigns c ON c.store_id=p.store_id AND c.id=p.campaign_id WHERE p.store_id=cu.store_id AND p.customer_id=cu.id),'scratchcards',(SELECT count(*) FROM public.loyalty_scratchcards sc WHERE sc.store_id=cu.store_id AND sc.customer_id=cu.id AND sc.status IN ('ready','revealed','reserved'))) ORDER BY cu.created_at DESC) FROM public.store_customers cu WHERE cu.store_id=p_store_id),'[]'::jsonb)
 );
END;
$function$;
REVOKE ALL ON FUNCTION public.get_store_loyalty_overview(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_store_loyalty_overview(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.register_store_customer(p_store_slug text,p_full_name text,p_phone text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE sid uuid; cid uuid; campaign record; prog record; reward_id uuid; next_milestone integer;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre ou crie uma conta para se cadastrar na loja.'; END IF;
 IF length(trim(coalesce(p_full_name,''))) NOT BETWEEN 1 AND 100 OR length(trim(coalesce(p_phone,''))) NOT BETWEEN 7 AND 30 THEN RAISE EXCEPTION 'Informe nome e telefone válidos.'; END IF;
 SELECT id INTO sid FROM public.stores WHERE slug=lower(trim(p_store_slug)) AND is_published AND approval_status='approved';
 IF sid IS NULL THEN RAISE EXCEPTION 'Loja não encontrada.'; END IF;
 INSERT INTO public.store_customers(store_id,user_id,full_name,phone,email)
 VALUES(sid,auth.uid(),trim(p_full_name),trim(p_phone),lower(auth.jwt()->>'email'))
 ON CONFLICT(store_id,user_id) DO UPDATE SET full_name=EXCLUDED.full_name,phone=EXCLUDED.phone,email=EXCLUDED.email,updated_at=now()
 RETURNING id INTO cid;
 FOR campaign IN SELECT c.* FROM public.loyalty_campaigns c WHERE c.store_id=sid AND c.is_active AND c.trigger_mode='every_paid_order'
    AND (c.starts_at IS NULL OR c.starts_at<=now()) AND (c.ends_at IS NULL OR c.ends_at>now())
 LOOP
   PERFORM pg_advisory_xact_lock(hashtextextended(sid::text||':'||cid::text||':'||campaign.id::text,0));
   IF EXISTS(SELECT 1 FROM public.loyalty_scratchcards sc WHERE sc.store_id=sid AND sc.campaign_id=campaign.id AND sc.customer_id=cid) THEN CONTINUE; END IF;
   SELECT r.id INTO reward_id FROM public.loyalty_campaign_rewards r WHERE r.store_id=sid AND r.campaign_id=campaign.id AND r.reward_type='free_delivery' AND r.is_active ORDER BY r.created_at,r.id LIMIT 1;
   IF reward_id IS NULL THEN CONTINUE; END IF;
   UPDATE public.loyalty_campaign_progress SET rewards_earned=rewards_earned+1,updated_at=now() WHERE store_id=sid AND campaign_id=campaign.id AND customer_id=cid RETURNING * INTO prog;
   IF NOT FOUND THEN INSERT INTO public.loyalty_campaign_progress(store_id,campaign_id,customer_id,metric_value,rewards_earned) VALUES(sid,campaign.id,cid,0,1); SELECT * INTO prog FROM public.loyalty_campaign_progress WHERE store_id=sid AND campaign_id=campaign.id AND customer_id=cid; END IF;
   next_milestone:=prog.rewards_earned;
   INSERT INTO public.loyalty_scratchcards(store_id,campaign_id,customer_id,source_order_id,reward_id,milestone)
   SELECT sid,campaign.id,cid,po.order_id,reward_id,next_milestone FROM public.loyalty_processed_orders po WHERE po.store_id=sid AND po.customer_id=cid ORDER BY po.processed_at DESC LIMIT 1;
   IF NOT FOUND THEN
     -- Registrations before the first paid order get their first card when that purchase is confirmed.
     UPDATE public.loyalty_campaign_progress SET rewards_earned=greatest(rewards_earned-1,0) WHERE store_id=sid AND campaign_id=campaign.id AND customer_id=cid;
   END IF;
 END LOOP;
 RETURN cid;
END;
$function$;
REVOKE ALL ON FUNCTION public.register_store_customer(text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_store_customer(text,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.add_loyalty_campaign_reward(p_campaign_id uuid,p_reward jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE camp record; prize_id uuid; prize_type text; prize_title text; prize_product uuid; prize_amount numeric(10,2); prize_weight integer;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre no painel da loja.'; END IF;
 SELECT * INTO camp FROM public.loyalty_campaigns WHERE id=p_campaign_id FOR UPDATE;
 IF NOT FOUND OR NOT public.is_store_admin(camp.store_id) THEN RAISE EXCEPTION 'Campanha não encontrada ou sem permissão.'; END IF;
 IF camp.trigger_mode<>'every_paid_order' THEN RAISE EXCEPTION 'Adicionar prêmios sem alterar a meta está disponível para campanhas por compra paga.'; END IF;
 prize_type:=p_reward->>'type';prize_title:=nullif(trim(coalesce(p_reward->>'title','')),'');prize_product:=nullif(p_reward->>'product_id','')::uuid;prize_amount:=coalesce(nullif(p_reward->>'amount','')::numeric,0);prize_weight:=coalesce(nullif(p_reward->>'weight','')::integer,1);
 IF prize_type NOT IN ('product','cashback','discount','free_delivery') OR prize_title IS NULL OR prize_weight NOT BETWEEN 1 AND 10000 THEN RAISE EXCEPTION 'Confira o tipo, nome e peso do prêmio.'; END IF;
 IF prize_type='free_delivery' AND EXISTS(SELECT 1 FROM public.loyalty_campaign_rewards r WHERE r.store_id=camp.store_id AND r.campaign_id=camp.id AND r.reward_type='free_delivery') THEN RAISE EXCEPTION 'Frete grátis é um prêmio único da primeira raspadinha e não pode ser acrescentado de novo.'; END IF;
 IF prize_type='product' AND NOT EXISTS(SELECT 1 FROM public.products p WHERE p.store_id=camp.store_id AND p.id=prize_product AND p.sale_type='unit') THEN RAISE EXCEPTION 'O produto precisa pertencer à loja e ser vendido por unidade.'; END IF;
 IF prize_type IN ('discount','cashback') AND prize_amount<=0 THEN RAISE EXCEPTION 'Informe um valor maior que zero.'; END IF;
 IF EXISTS(SELECT 1 FROM public.loyalty_campaign_rewards r WHERE r.store_id=camp.store_id AND r.campaign_id=camp.id AND r.is_active AND r.reward_type=prize_type AND r.product_id IS NOT DISTINCT FROM prize_product AND r.amount=prize_amount) THEN RAISE EXCEPTION 'Este prêmio já está cadastrado nesta campanha.'; END IF;
 INSERT INTO public.loyalty_campaign_rewards(store_id,campaign_id,reward_type,title,product_id,amount,weight,is_active)
 VALUES(camp.store_id,camp.id,prize_type,prize_title,prize_product,prize_amount,prize_weight,true) RETURNING id INTO prize_id;
 RETURN prize_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.add_loyalty_campaign_reward(uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_loyalty_campaign_reward(uuid,jsonb) TO authenticated;
