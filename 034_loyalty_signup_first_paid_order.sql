-- Extend every-paid-order campaigns with an explicit starter prize. Registration itself does not issue a card.
CREATE OR REPLACE FUNCTION public.create_loyalty_campaign_with_rewards(
 p_store_id uuid,p_name text,p_description text,p_goal_type text,p_goal_value numeric,
 p_qualifying_product_id uuid,p_rewards jsonb,p_trigger_mode text DEFAULT 'goal'
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE campaign_id uuid; reward jsonb; has_extra_reward boolean:=false; starter_title text;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) THEN RAISE EXCEPTION 'Sem permissão para configurar campanhas.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.stores s WHERE s.id=p_store_id AND s.approval_status='approved') THEN RAISE EXCEPTION 'Loja não aprovada.'; END IF;
 IF p_trigger_mode NOT IN ('goal','every_paid_order') THEN RAISE EXCEPTION 'Gatilho inválido.'; END IF;
 IF p_goal_type NOT IN ('paid_orders','spend_total','product_quantity') OR coalesce(p_goal_value,0)<=0 THEN RAISE EXCEPTION 'Meta de campanha inválida.'; END IF;
 IF p_goal_type='product_quantity' AND NOT EXISTS(SELECT 1 FROM public.products p WHERE p.id=p_qualifying_product_id AND p.store_id=p_store_id) THEN RAISE EXCEPTION 'Produto da meta não pertence à loja.'; END IF;
 IF jsonb_typeof(p_rewards)<>'array' OR jsonb_array_length(p_rewards)>20 OR (p_trigger_mode='goal' AND jsonb_array_length(p_rewards)<1) THEN RAISE EXCEPTION 'Cadastre os prêmios da campanha.'; END IF;
 starter_title:=coalesce(nullif(trim(p_description),''),'Frete grátis no próximo pedido');
 IF p_trigger_mode='every_paid_order' THEN starter_title:='Frete grátis no próximo pedido'; END IF;
 INSERT INTO public.loyalty_campaigns(store_id,name,description,goal_type,goal_value,qualifying_product_id,is_active,trigger_mode)
 VALUES(p_store_id,trim(p_name),coalesce(p_description,''),p_goal_type,p_goal_value,p_qualifying_product_id,false,p_trigger_mode)
 RETURNING id INTO campaign_id;
 IF p_trigger_mode='every_paid_order' THEN
  INSERT INTO public.loyalty_campaign_rewards(store_id,campaign_id,reward_type,title,amount,weight,is_active)
  VALUES(p_store_id,campaign_id,'free_delivery',starter_title,0,1,true);
 END IF;
 FOR reward IN SELECT value FROM jsonb_array_elements(p_rewards) LOOP
  IF reward->>'type' NOT IN ('product','cashback','discount','free_delivery') THEN RAISE EXCEPTION 'Tipo de prêmio inválido.'; END IF;
  IF p_trigger_mode='every_paid_order' AND reward->>'type'='free_delivery' THEN CONTINUE; END IF;
  IF reward->>'type'='product' AND NOT EXISTS(SELECT 1 FROM public.products p WHERE p.id=(reward->>'product_id')::uuid AND p.store_id=p_store_id AND p.sale_type='unit') THEN RAISE EXCEPTION 'Produto do prêmio precisa pertencer à loja e ser vendido por unidade.'; END IF;
  IF nullif(trim(coalesce(reward->>'title','')),'') IS NULL THEN RAISE EXCEPTION 'Informe o nome de cada prêmio.'; END IF;
  INSERT INTO public.loyalty_campaign_rewards(store_id,campaign_id,reward_type,title,product_id,amount,weight,is_active)
  VALUES(p_store_id,campaign_id,reward->>'type',trim(reward->>'title'),nullif(reward->>'product_id','')::uuid,
   coalesce(nullif(reward->>'amount','')::numeric,0),coalesce(nullif(reward->>'weight','')::integer,1),true);
  IF reward->>'type'<>'free_delivery' THEN has_extra_reward:=true; END IF;
 END LOOP;
 -- Extra prizes may be added later in the admin; customers only earn a card when a new distinct prize exists.
 RETURN campaign_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.create_loyalty_campaign_with_rewards(uuid,text,text,text,numeric,uuid,jsonb,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_loyalty_campaign_with_rewards(uuid,text,text,text,numeric,uuid,jsonb,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.register_store_customer(p_store_slug text,p_full_name text,p_phone text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE sid uuid; cid uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre ou crie uma conta para se cadastrar na loja.'; END IF;
 IF length(trim(coalesce(p_full_name,''))) NOT BETWEEN 1 AND 100 OR length(trim(coalesce(p_phone,''))) NOT BETWEEN 7 AND 30 THEN RAISE EXCEPTION 'Informe nome e telefone válidos.'; END IF;
 SELECT id INTO sid FROM public.stores WHERE slug=lower(trim(p_store_slug)) AND is_published AND approval_status='approved';
 IF sid IS NULL THEN RAISE EXCEPTION 'Loja não encontrada.'; END IF;
 INSERT INTO public.store_customers(store_id,user_id,full_name,phone,email)
 VALUES(sid,auth.uid(),trim(p_full_name),trim(p_phone),lower(auth.jwt()->>'email'))
 ON CONFLICT(store_id,user_id) DO UPDATE SET full_name=EXCLUDED.full_name,phone=EXCLUDED.phone,email=EXCLUDED.email,updated_at=now()
 RETURNING id INTO cid;
 RETURN cid;
END;
$function$;
REVOKE ALL ON FUNCTION public.register_store_customer(text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_store_customer(text,text,text) TO authenticated;
