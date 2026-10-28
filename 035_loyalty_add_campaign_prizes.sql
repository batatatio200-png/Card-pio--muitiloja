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
 IF EXISTS(SELECT 1 FROM public.loyalty_campaign_rewards r WHERE r.store_id=camp.store_id AND r.campaign_id=camp.id AND r.is_active AND r.reward_type=prize_type AND r.product_id IS NOT DISTINCT FROM prize_product AND r.amount=prize_amount AND lower(r.title)=lower(prize_title)) THEN RAISE EXCEPTION 'Este prêmio já está cadastrado nesta campanha.'; END IF;
 INSERT INTO public.loyalty_campaign_rewards(store_id,campaign_id,reward_type,title,product_id,amount,weight,is_active)
 VALUES(camp.store_id,camp.id,prize_type,prize_title,prize_product,prize_amount,prize_weight,true) RETURNING id INTO prize_id;
 RETURN prize_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.add_loyalty_campaign_reward(uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_loyalty_campaign_reward(uuid,jsonb) TO authenticated;
