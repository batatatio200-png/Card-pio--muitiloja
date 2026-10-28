CREATE OR REPLACE FUNCTION public.create_loyalty_campaign_with_rewards(
 p_store_id uuid,p_name text,p_description text,p_goal_type text,p_goal_value numeric,
 p_qualifying_product_id uuid,p_rewards jsonb
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE campaign_id uuid; reward jsonb; n integer:=0;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Sem permissão para configurar campanhas.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.approval_status='approved') THEN RAISE EXCEPTION 'Loja não aprovada.'; END IF;
 IF p_goal_type NOT IN ('paid_orders','spend_total','product_quantity') OR p_goal_value<=0 THEN RAISE EXCEPTION 'Meta de campanha inválida.'; END IF;
 IF p_goal_type='product_quantity' AND NOT EXISTS(SELECT 1 FROM public.products p WHERE p.id=p_qualifying_product_id AND p.store_id=p_store_id) THEN RAISE EXCEPTION 'Produto da meta não pertence à loja.'; END IF;
 IF jsonb_typeof(p_rewards)<>'array' OR jsonb_array_length(p_rewards)<1 OR jsonb_array_length(p_rewards)>20 THEN RAISE EXCEPTION 'Cadastre de 1 a 20 prêmios garantidos.'; END IF;
 INSERT INTO public.loyalty_campaigns(store_id,name,description,goal_type,goal_value,qualifying_product_id,is_active)
 VALUES(p_store_id,trim(p_name),coalesce(p_description,''),p_goal_type,p_goal_value,p_qualifying_product_id,false)
 RETURNING id INTO campaign_id;
 FOR reward IN SELECT value FROM jsonb_array_elements(p_rewards) LOOP
  n:=n+1;
  IF reward->>'type' NOT IN ('product','cashback','discount','free_delivery') THEN RAISE EXCEPTION 'Tipo de prêmio inválido.'; END IF;
  IF reward->>'type'='product' AND NOT EXISTS(SELECT 1 FROM public.products p WHERE p.id=(reward->>'product_id')::uuid AND p.store_id=p_store_id) THEN RAISE EXCEPTION 'Produto do prêmio não pertence à loja.'; END IF;
  INSERT INTO public.loyalty_campaign_rewards(store_id,campaign_id,reward_type,title,product_id,amount,weight,is_active)
  VALUES(p_store_id,campaign_id,reward->>'type',trim(reward->>'title'),nullif(reward->>'product_id','')::uuid,
   coalesce(nullif(reward->>'amount','')::numeric,0),coalesce(nullif(reward->>'weight','')::integer,1),true);
 END LOOP;
 RETURN campaign_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.create_loyalty_campaign_with_rewards(uuid,text,text,text,numeric,uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_loyalty_campaign_with_rewards(uuid,text,text,text,numeric,uuid,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_store_loyalty_overview(p_store_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Sem permissão para ver campanhas.'; END IF;
 RETURN jsonb_build_object(
  'campaigns',coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'description',c.description,'goal_type',c.goal_type,'goal_value',c.goal_value,'qualifying_product_id',c.qualifying_product_id,'is_active',c.is_active,'rewards',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',r.id,'type',r.reward_type,'title',r.title,'amount',r.amount,'weight',r.weight,'product_id',r.product_id) ORDER BY r.created_at),'[]'::jsonb) FROM public.loyalty_campaign_rewards r WHERE r.store_id=p_store_id AND r.campaign_id=c.id)) ORDER BY c.created_at DESC) FROM public.loyalty_campaigns c WHERE c.store_id=p_store_id),'[]'::jsonb),
  'customers',coalesce((SELECT jsonb_agg(jsonb_build_object('id',cu.id,'name',cu.full_name,'phone',cu.phone,'email',cu.email,'campaigns',(SELECT coalesce(jsonb_agg(jsonb_build_object('campaign',c.name,'progress',p.metric_value,'goal',c.goal_value,'earned',p.rewards_earned) ORDER BY c.name),'[]'::jsonb) FROM public.loyalty_campaign_progress p JOIN public.loyalty_campaigns c ON c.store_id=p.store_id AND c.id=p.campaign_id WHERE p.store_id=cu.store_id AND p.customer_id=cu.id),'scratchcards',(SELECT count(*) FROM public.loyalty_scratchcards sc WHERE sc.store_id=cu.store_id AND sc.customer_id=cu.id AND sc.status IN ('ready','revealed','reserved'))) ORDER BY cu.created_at DESC) FROM public.store_customers cu WHERE cu.store_id=p_store_id),'[]'::jsonb)
 );
END;
$function$;
REVOKE ALL ON FUNCTION public.get_store_loyalty_overview(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_store_loyalty_overview(uuid) TO authenticated;
