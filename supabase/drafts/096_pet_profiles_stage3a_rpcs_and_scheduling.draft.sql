-- Stage 3A RPC/scheduling draft. Apply only in isolated TEST, after drafts 093, 094 and 095.
-- No production migration, app UI or deployment. Public booking writes remain service_role-only.

CREATE OR REPLACE FUNCTION public.booking_pet_is_store_member(p_store_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS(
    SELECT 1 FROM public.store_members m
    WHERE m.store_id=p_store_id
      AND m.user_id=auth.uid()
      AND m.role::text IN ('owner','admin','cashier','waiter')
  );
$$;
REVOKE ALL ON FUNCTION public.booking_pet_is_store_member(uuid) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.booking_pet_option_is_allowed(
  p_store_id uuid,p_option_type text,p_option_value text
)
RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_configured boolean; v_allowed boolean; v_value text:=lower(trim(coalesce(p_option_value,'')));
BEGIN
  IF p_option_value IS NULL THEN RETURN true; END IF;
  IF p_option_type NOT IN ('size','coat','grooming_style') THEN RETURN false; END IF;
  SELECT EXISTS(SELECT 1 FROM public.booking_pet_store_options o WHERE o.store_id=p_store_id AND o.option_type=p_option_type)
    INTO v_configured;
  IF v_configured THEN
    SELECT EXISTS(SELECT 1 FROM public.booking_pet_store_options o WHERE o.store_id=p_store_id
      AND o.option_type=p_option_type AND o.is_active AND lower(trim(o.option_value))=v_value) INTO v_allowed;
    RETURN v_allowed;
  END IF;
  IF p_option_type='size' THEN RETURN v_value=ANY(ARRAY['pequeno','médio','grande','gigante']); END IF;
  IF p_option_type='coat' THEN RETURN v_value=ANY(ARRAY['curta','média','longa','dupla','encaracolada','sem pelo']); END IF;
  RETURN v_value=ANY(ARRAY['higiênica','na máquina','na tesoura','padrão da raça']);
END;
$$;
REVOKE ALL ON FUNCTION public.booking_pet_option_is_allowed(uuid,text,text) FROM PUBLIC,anon,authenticated;

-- Read is an explicit allowlist: owner/admin/cashier/waiter only.
-- Kitchen, unknown future roles, and guest-link/token identities are denied.
-- List deliberately returns only has_alerts, never the private alert text.
CREATE OR REPLACE FUNCTION public.booking_pet_admin_list(
  p_store_id uuid,p_customer_id uuid DEFAULT NULL,p_include_inactive boolean DEFAULT false
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.booking_pet_is_store_member(p_store_id)
     OR NOT public.booking_store_module_enabled(p_store_id,'appointment') THEN
    RAISE EXCEPTION 'Acesso restrito à equipe autenticada desta loja.';
  END IF;
  IF p_customer_id IS NOT NULL AND NOT EXISTS(
    SELECT 1 FROM public.booking_customers c WHERE c.id=p_customer_id AND c.store_id=p_store_id
  ) THEN RAISE EXCEPTION 'Tutor não encontrado nesta loja.'; END IF;
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
      'id',p.id,'customer_id',p.customer_id,'name',p.name,'species',p.species,
      'breed',p.breed,'birth_date',p.birth_date,'size_label',p.size_label,'coat_type',p.coat_type,
      'sex',p.sex,'is_neutered',p.is_neutered,'general_notes',p.general_notes,
      'has_alerts',nullif(trim(coalesce(p.care_alerts,'')),'') IS NOT NULL,
      'is_active',p.is_active,'created_at',p.created_at,'updated_at',p.updated_at
    ) ORDER BY lower(p.name),p.id)
    FROM public.booking_pets p WHERE p.store_id=p_store_id
      AND (p_customer_id IS NULL OR p.customer_id=p_customer_id)
      AND (coalesce(p_include_inactive,false) OR p.is_active)
  ),'[]'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.booking_pet_admin_list(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.booking_pet_admin_list(uuid,uuid,boolean) TO authenticated;

-- Read: individual ficha only; each view is audit-stamped and audit details never include alert content.
CREATE OR REPLACE FUNCTION public.booking_pet_admin_get(p_store_id uuid,p_pet_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_pet public.booking_pets%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public.booking_pet_is_store_member(p_store_id)
     OR NOT public.booking_store_module_enabled(p_store_id,'appointment') THEN
    RAISE EXCEPTION 'Acesso restrito à equipe autenticada desta loja.';
  END IF;
  SELECT * INTO v_pet FROM public.booking_pets p WHERE p.id=p_pet_id AND p.store_id=p_store_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Pet não encontrado nesta loja.'; END IF;
  INSERT INTO public.booking_pet_audit_events(store_id,pet_id,customer_id,actor_id,event_type,details)
  VALUES(p_store_id,v_pet.id,v_pet.customer_id,auth.uid(),'viewed',jsonb_build_object('action','viewed'));
  RETURN jsonb_build_object(
    'id',v_pet.id,'store_id',v_pet.store_id,'customer_id',v_pet.customer_id,
    'name',v_pet.name,'species',v_pet.species,'breed',v_pet.breed,'birth_date',v_pet.birth_date,
    'size_label',v_pet.size_label,'coat_type',v_pet.coat_type,'sex',v_pet.sex,
    'is_neutered',v_pet.is_neutered,'general_notes',v_pet.general_notes,
    'care_alerts',v_pet.care_alerts,'is_active',v_pet.is_active,
    'created_at',v_pet.created_at,'updated_at',v_pet.updated_at
  );
END;
$$;
REVOKE ALL ON FUNCTION public.booking_pet_admin_get(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.booking_pet_admin_get(uuid,uuid) TO authenticated;

-- Owner/admin write: full profile; never puts values, especially alerts, into audit details.
CREATE OR REPLACE FUNCTION public.booking_pet_admin_save_profile(
  p_store_id uuid,p_pet_id uuid,p_customer_id uuid,p_name text,p_species text,p_breed text,
  p_birth_date date,p_size_label text,p_coat_type text,p_sex text,p_is_neutered boolean,
  p_general_notes text,p_care_alerts text,p_is_active boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_id uuid; v_old public.booking_pets%ROWTYPE; v_fields text[]:=ARRAY[]::text[];
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id)
     OR NOT public.booking_store_module_enabled(p_store_id,'appointment') THEN
    RAISE EXCEPTION 'Criação e edição restritas ao owner/admin desta loja.';
  END IF;
  IF p_customer_id IS NULL OR length(trim(coalesce(p_name,''))) NOT BETWEEN 1 AND 120
    OR length(trim(coalesce(p_species,''))) NOT BETWEEN 1 AND 60
    OR (p_breed IS NOT NULL AND length(trim(p_breed)) NOT BETWEEN 1 AND 80)
    OR (p_birth_date IS NOT NULL AND p_birth_date>current_date)
    OR (p_sex IS NOT NULL AND length(trim(p_sex)) NOT BETWEEN 1 AND 30)
    OR length(coalesce(p_general_notes,''))>4000 OR length(coalesce(p_care_alerts,''))>4000 THEN
    RAISE EXCEPTION 'Dados da ficha inválidos.';
  END IF;
  IF NOT public.booking_pet_option_is_allowed(p_store_id,'size',p_size_label)
    OR NOT public.booking_pet_option_is_allowed(p_store_id,'coat',p_coat_type) THEN
    RAISE EXCEPTION 'Porte ou pelagem não configurado para esta loja.';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.booking_customers c WHERE c.id=p_customer_id AND c.store_id=p_store_id) THEN
    RAISE EXCEPTION 'Tutor não encontrado nesta loja.';
  END IF;
  IF p_pet_id IS NULL THEN
    INSERT INTO public.booking_pets(store_id,customer_id,name,species,breed,birth_date,size_label,coat_type,sex,is_neutered,general_notes,care_alerts,is_active,updated_at)
    VALUES(p_store_id,p_customer_id,trim(p_name),trim(p_species),nullif(trim(coalesce(p_breed,'')),''),p_birth_date,
      nullif(trim(coalesce(p_size_label,'')),''),nullif(trim(coalesce(p_coat_type,'')),''),nullif(trim(coalesce(p_sex,'')),''),
      p_is_neutered,nullif(trim(coalesce(p_general_notes,'')),''),nullif(trim(coalesce(p_care_alerts,'')),''),coalesce(p_is_active,true),now())
    RETURNING id INTO v_id;
    INSERT INTO public.booking_pet_audit_events(store_id,pet_id,customer_id,actor_id,event_type,details)
    VALUES(p_store_id,v_id,p_customer_id,auth.uid(),'created',jsonb_build_object('fields',jsonb_build_array('name','species','breed','birth_date','size_label','coat_type','sex','is_neutered','general_notes','care_alerts','is_active')));
    RETURN v_id;
  END IF;
  SELECT * INTO v_old FROM public.booking_pets p WHERE p.id=p_pet_id AND p.store_id=p_store_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Pet não encontrado nesta loja.'; END IF;
  IF v_old.customer_id IS DISTINCT FROM p_customer_id THEN RAISE EXCEPTION 'O tutor do pet não pode ser trocado por esta operação.'; END IF;
  IF v_old.name IS DISTINCT FROM trim(p_name) THEN v_fields:=array_append(v_fields,'name'); END IF;
  IF v_old.species IS DISTINCT FROM trim(p_species) THEN v_fields:=array_append(v_fields,'species'); END IF;
  IF v_old.breed IS DISTINCT FROM nullif(trim(coalesce(p_breed,'')),'') THEN v_fields:=array_append(v_fields,'breed'); END IF;
  IF v_old.birth_date IS DISTINCT FROM p_birth_date THEN v_fields:=array_append(v_fields,'birth_date'); END IF;
  IF v_old.size_label IS DISTINCT FROM nullif(trim(coalesce(p_size_label,'')),'') THEN v_fields:=array_append(v_fields,'size_label'); END IF;
  IF v_old.coat_type IS DISTINCT FROM nullif(trim(coalesce(p_coat_type,'')),'') THEN v_fields:=array_append(v_fields,'coat_type'); END IF;
  IF v_old.sex IS DISTINCT FROM nullif(trim(coalesce(p_sex,'')),'') THEN v_fields:=array_append(v_fields,'sex'); END IF;
  IF v_old.is_neutered IS DISTINCT FROM p_is_neutered THEN v_fields:=array_append(v_fields,'is_neutered'); END IF;
  IF v_old.general_notes IS DISTINCT FROM nullif(trim(coalesce(p_general_notes,'')),'') THEN v_fields:=array_append(v_fields,'general_notes'); END IF;
  IF v_old.care_alerts IS DISTINCT FROM nullif(trim(coalesce(p_care_alerts,'')),'') THEN v_fields:=array_append(v_fields,'care_alerts'); END IF;
  IF v_old.is_active IS DISTINCT FROM coalesce(p_is_active,false) THEN v_fields:=array_append(v_fields,'is_active'); END IF;
  UPDATE public.booking_pets SET name=trim(p_name),species=trim(p_species),breed=nullif(trim(coalesce(p_breed,'')),''),birth_date=p_birth_date,
    size_label=nullif(trim(coalesce(p_size_label,'')),''),coat_type=nullif(trim(coalesce(p_coat_type,'')),''),sex=nullif(trim(coalesce(p_sex,'')),''),
    is_neutered=p_is_neutered,general_notes=nullif(trim(coalesce(p_general_notes,'')),''),care_alerts=nullif(trim(coalesce(p_care_alerts,'')),''),
    is_active=coalesce(p_is_active,false),updated_at=now() WHERE id=p_pet_id AND store_id=p_store_id;
  IF cardinality(v_fields)>0 THEN
    INSERT INTO public.booking_pet_audit_events(store_id,pet_id,customer_id,actor_id,event_type,details)
    VALUES(p_store_id,p_pet_id,p_customer_id,auth.uid(),'updated',jsonb_build_object('fields',to_jsonb(v_fields)));
  END IF;
  RETURN p_pet_id;
END;
$$;
REVOKE ALL ON FUNCTION public.booking_pet_admin_save_profile(uuid,uuid,uuid,text,text,text,date,text,text,text,boolean,text,text,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.booking_pet_admin_save_profile(uuid,uuid,uuid,text,text,text,date,text,text,text,boolean,text,text,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.booking_pet_admin_set_option(
  p_store_id uuid,p_option_type text,p_option_value text,p_display_order integer,p_is_active boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) OR NOT public.booking_store_module_enabled(p_store_id,'appointment') THEN
    RAISE EXCEPTION 'Configuração restrita ao owner/admin desta loja.';
  END IF;
  IF p_option_type NOT IN ('size','coat','grooming_style') OR length(trim(coalesce(p_option_value,''))) NOT BETWEEN 1 AND 80
    OR p_display_order NOT BETWEEN 0 AND 10000 THEN RAISE EXCEPTION 'Opção inválida.'; END IF;
  INSERT INTO public.booking_pet_store_options(store_id,option_type,option_value,display_order,is_active,updated_at)
  VALUES(p_store_id,p_option_type,trim(p_option_value),p_display_order,coalesce(p_is_active,true),now())
  ON CONFLICT(store_id,option_type,option_value) DO UPDATE SET display_order=excluded.display_order,is_active=excluded.is_active,updated_at=now()
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.booking_pet_admin_set_option(uuid,text,text,integer,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.booking_pet_admin_set_option(uuid,text,text,integer,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.booking_pet_admin_save_service_rule(
  p_store_id uuid,p_service_id uuid,p_size_label text,p_coat_type text,p_price_cents integer,p_duration_minutes integer,p_is_active boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_store_admin(p_store_id) OR NOT public.booking_store_module_enabled(p_store_id,'appointment') THEN
    RAISE EXCEPTION 'Regra de preço/duração restrita ao owner/admin desta loja.';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.booking_services s WHERE s.id=p_service_id AND s.store_id=p_store_id AND s.booking_kind='appointment') THEN
    RAISE EXCEPTION 'Serviço não encontrado nesta loja.';
  END IF;
  IF NOT public.booking_pet_option_is_allowed(p_store_id,'size',p_size_label)
    OR NOT public.booking_pet_option_is_allowed(p_store_id,'coat',p_coat_type)
    OR p_price_cents<0 OR p_duration_minutes NOT BETWEEN 5 AND 1440
    OR (SELECT coalesce(deposit_cents,0) FROM public.booking_services WHERE id=p_service_id AND store_id=p_store_id)>p_price_cents THEN RAISE EXCEPTION 'Regra inválida.'; END IF;
  INSERT INTO public.booking_service_pet_pricing_rules(store_id,service_id,size_label,coat_type,price_cents,duration_minutes,is_active,updated_at)
  VALUES(p_store_id,p_service_id,trim(p_size_label),trim(p_coat_type),p_price_cents,p_duration_minutes,coalesce(p_is_active,true),now())
  ON CONFLICT(store_id,service_id,size_label,coat_type) DO UPDATE SET price_cents=excluded.price_cents,
    duration_minutes=excluded.duration_minutes,is_active=excluded.is_active,updated_at=now()
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.booking_pet_admin_save_service_rule(uuid,uuid,text,text,integer,integer,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.booking_pet_admin_save_service_rule(uuid,uuid,text,text,integer,integer,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.booking_public_get_pet_service_quote(
  p_slug text,p_service_id uuid,p_size_label text,p_coat_type text,p_grooming_style text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_store public.stores%ROWTYPE; v_settings public.booking_settings%ROWTYPE; v_service public.booking_services%ROWTYPE;
  v_rule public.booking_service_pet_pricing_rules%ROWTYPE; v_price integer; v_duration integer;
BEGIN
  SELECT * INTO v_store FROM public.stores WHERE slug=lower(trim(coalesce(p_slug,''))) AND approval_status='approved' LIMIT 1;
  IF NOT FOUND OR NOT public.booking_store_module_enabled(v_store.id,'appointment') THEN RAISE EXCEPTION 'Estabelecimento não encontrado.'; END IF;
  SELECT * INTO v_settings FROM public.booking_settings WHERE store_id=v_store.id AND public_listing_enabled;
  IF NOT FOUND THEN RAISE EXCEPTION 'A agenda pública ainda não está ativa.'; END IF;
  SELECT * INTO v_service FROM public.booking_services WHERE id=p_service_id AND store_id=v_store.id AND is_active AND booking_kind='appointment';
  IF NOT FOUND THEN RAISE EXCEPTION 'Serviço de agendamento indisponível.'; END IF;
  IF NOT public.booking_pet_option_is_allowed(v_store.id,'size',p_size_label)
    OR NOT public.booking_pet_option_is_allowed(v_store.id,'coat',p_coat_type)
    OR (p_grooming_style IS NOT NULL AND NOT public.booking_pet_option_is_allowed(v_store.id,'grooming_style',p_grooming_style)) THEN
    RAISE EXCEPTION 'Seleção de porte, pelagem ou tosa inválida.';
  END IF;
  SELECT * INTO v_rule FROM public.booking_service_pet_pricing_rules r
    WHERE r.store_id=v_store.id AND r.service_id=v_service.id AND r.size_label=trim(p_size_label)
      AND r.coat_type=trim(p_coat_type) AND r.is_active;
  v_price:=coalesce(v_rule.price_cents,v_service.price_cents);
  v_duration:=coalesce(v_rule.duration_minutes,v_service.duration_minutes);
  IF v_price IS NOT NULL AND coalesce(v_service.deposit_cents,0)>v_price THEN RAISE EXCEPTION 'Regra de preço incompatível com o sinal configurado.'; END IF;
  RETURN jsonb_build_object('service_id',v_service.id,'price_cents',v_price,'duration_minutes',v_duration,
    'deposit_cents',v_service.deposit_cents,'size_label',trim(p_size_label),'coat_type',trim(p_coat_type),
    'grooming_style',nullif(trim(coalesce(p_grooming_style,'')),''));
END;
$$;
REVOKE ALL ON FUNCTION public.booking_public_get_pet_service_quote(text,uuid,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.booking_public_get_pet_service_quote(text,uuid,text,text,text) TO anon,authenticated,service_role;

-- Publicly visible pet options only; never reads or emits customer/pet profile data.
CREATE OR REPLACE FUNCTION public.booking_public_get_pet_options(p_slug text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE s public.stores%ROWTYPE; cfg public.booking_settings%ROWTYPE; sizes jsonb; coats jsonb; styles jsonb;
BEGIN
 SELECT * INTO s FROM public.stores WHERE slug=lower(trim(coalesce(p_slug,''))) AND approval_status='approved' LIMIT 1;
 IF NOT FOUND OR NOT public.booking_store_module_enabled(s.id,'appointment') THEN RAISE EXCEPTION 'Estabelecimento não encontrado.'; END IF;
 SELECT * INTO cfg FROM public.booking_settings WHERE store_id=s.id AND public_listing_enabled;
 IF NOT FOUND THEN RAISE EXCEPTION 'A agenda pública ainda não está ativa.'; END IF;
 SELECT coalesce(jsonb_agg(option_value ORDER BY display_order,option_value),'[]'::jsonb) INTO sizes FROM public.booking_pet_store_options WHERE store_id=s.id AND option_type='size' AND is_active;
 SELECT coalesce(jsonb_agg(option_value ORDER BY display_order,option_value),'[]'::jsonb) INTO coats FROM public.booking_pet_store_options WHERE store_id=s.id AND option_type='coat' AND is_active;
 SELECT coalesce(jsonb_agg(option_value ORDER BY display_order,option_value),'[]'::jsonb) INTO styles FROM public.booking_pet_store_options WHERE store_id=s.id AND option_type='grooming_style' AND is_active;
 IF NOT EXISTS(SELECT 1 FROM public.booking_pet_store_options WHERE store_id=s.id AND option_type='size') THEN sizes:='["pequeno","médio","grande","gigante"]'::jsonb; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.booking_pet_store_options WHERE store_id=s.id AND option_type='coat') THEN coats:='["curta","média","longa","dupla","encaracolada","sem pelo"]'::jsonb; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.booking_pet_store_options WHERE store_id=s.id AND option_type='grooming_style') THEN styles:='["higiênica","na máquina","na tesoura","padrão da raça"]'::jsonb; END IF;
 RETURN jsonb_build_object('sizes',sizes,'coat_types',coats,'grooming_styles',styles);
END; $$;
REVOKE ALL ON FUNCTION public.booking_public_get_pet_options(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.booking_public_get_pet_options(text) TO anon,authenticated,service_role;

-- Duration-aware public availability. All active overlaps consume resource capacity across every interval they cover.
CREATE OR REPLACE FUNCTION public.booking_public_list_pet_slots(
  p_slug text,p_service_id uuid,p_local_date date,p_resource_id uuid,p_size_label text,p_coat_type text,p_grooming_style text DEFAULT NULL
)
RETURNS TABLE(slot_start timestamptz,local_label text,resource_id uuid,resource_name text,price_cents integer,duration_minutes integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_store public.stores%ROWTYPE; v_settings public.booking_settings%ROWTYPE; v_quote jsonb;
  v_duration integer; v_price integer; v_local_now timestamp without time zone;
BEGIN
  SELECT * INTO v_store FROM public.stores WHERE slug=lower(trim(coalesce(p_slug,''))) AND approval_status='approved' LIMIT 1;
  IF NOT FOUND OR NOT public.booking_store_module_enabled(v_store.id,'appointment') THEN RAISE EXCEPTION 'Estabelecimento não encontrado.'; END IF;
  SELECT * INTO v_settings FROM public.booking_settings WHERE store_id=v_store.id AND public_listing_enabled;
  IF NOT FOUND THEN RAISE EXCEPTION 'A agenda pública ainda não está ativa.'; END IF;
  IF p_local_date IS NULL OR p_local_date<(now() AT TIME ZONE v_settings.timezone)::date
    OR p_local_date>(now() AT TIME ZONE v_settings.timezone)::date+v_settings.days_ahead THEN RAISE EXCEPTION 'Data fora do período de consulta.'; END IF;
  v_quote:=public.booking_public_get_pet_service_quote(p_slug,p_service_id,p_size_label,p_coat_type,p_grooming_style);
  v_duration:=(v_quote->>'duration_minutes')::integer; v_price:=(v_quote->>'price_cents')::integer;
  IF EXISTS(SELECT 1 FROM public.booking_service_resources WHERE store_id=v_store.id AND service_id=p_service_id) AND p_resource_id IS NULL THEN
    RAISE EXCEPTION 'Escolha um profissional ou recurso para este serviço.';
  END IF;
  IF p_resource_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.booking_service_resources sr JOIN public.booking_resources r ON r.id=sr.resource_id AND r.store_id=sr.store_id
    WHERE sr.store_id=v_store.id AND sr.service_id=p_service_id AND sr.resource_id=p_resource_id AND r.is_active) THEN
    RAISE EXCEPTION 'O recurso não está associado a este serviço.';
  END IF;
  v_local_now:=now() AT TIME ZONE v_settings.timezone;
  RETURN QUERY
  WITH eligible AS (
    SELECT r.id rid,r.name rname,r.capacity cap FROM public.booking_service_resources sr
      JOIN public.booking_resources r ON r.id=sr.resource_id AND r.store_id=sr.store_id
    WHERE sr.store_id=v_store.id AND sr.service_id=p_service_id AND r.is_active AND (p_resource_id IS NULL OR r.id=p_resource_id)
    UNION ALL
    SELECT NULL::uuid,NULL::text,1::integer WHERE NOT EXISTS(
      SELECT 1 FROM public.booking_service_resources WHERE store_id=v_store.id AND service_id=p_service_id)
  ), candidates AS (
    SELECT e.rid,e.rname,e.cap,g.local_start FROM eligible e
    JOIN public.booking_availability a ON a.store_id=v_store.id AND a.resource_id IS NOT DISTINCT FROM e.rid
      AND a.weekday_iso=extract(isodow FROM p_local_date)::smallint AND a.is_open
    CROSS JOIN LATERAL generate_series(p_local_date+a.opens_at,p_local_date+a.closes_at-make_interval(mins=>v_duration),
      make_interval(mins=>v_settings.slot_interval_minutes)) AS g(local_start)
    WHERE g.local_start>=v_local_now+make_interval(mins=>v_settings.minimum_notice_minutes)
      AND g.local_start+make_interval(mins=>v_duration)<=p_local_date+a.closes_at
  )
  SELECT c.local_start AT TIME ZONE v_settings.timezone,to_char(c.local_start,'HH24:MI'),c.rid,c.rname,v_price,v_duration
  FROM candidates c
  WHERE (SELECT count(*) FROM public.service_bookings b
    WHERE b.store_id=v_store.id AND b.resource_id IS NOT DISTINCT FROM c.rid
      AND b.status IN ('requested','awaiting_deposit','confirmed')
      AND (b.status='confirmed' OR b.expires_at>now())
      AND b.starts_at<(c.local_start+make_interval(mins=>v_duration)) AT TIME ZONE v_settings.timezone
      AND b.ends_at>c.local_start AT TIME ZONE v_settings.timezone)<c.cap
  ORDER BY c.local_start,c.rname;
END;
$$;
REVOKE ALL ON FUNCTION public.booking_public_list_pet_slots(text,uuid,date,uuid,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.booking_public_list_pet_slots(text,uuid,date,uuid,text,text,text) TO anon,authenticated,service_role;

-- Rate-limit identification attempts by a one-way store+normalized-phone fingerprint.
CREATE SCHEMA IF NOT EXISTS booking_private;
REVOKE ALL ON SCHEMA booking_private FROM PUBLIC,anon,authenticated,service_role;
CREATE TABLE IF NOT EXISTS booking_private.public_booking_phone_rate_limits(
  phone_fingerprint text PRIMARY KEY CHECK(phone_fingerprint ~ '^[0-9a-f]{64}$'),
  window_started_at timestamptz NOT NULL,
  request_count integer NOT NULL CHECK(request_count>=1),
  updated_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE booking_private.public_booking_phone_rate_limits FROM PUBLIC,anon,authenticated,service_role;
CREATE INDEX IF NOT EXISTS public_booking_phone_rate_limits_updated_idx ON booking_private.public_booking_phone_rate_limits(updated_at);
ALTER TABLE booking_private.public_booking_phone_rate_limits ENABLE ROW LEVEL SECURITY;
-- Trusted Netlify gateway computes HMAC-SHA256 over store_id + normalized phone
-- using the existing server-only rate-limit secret; raw numbers/plain hashes are not stored here.
CREATE OR REPLACE FUNCTION public.booking_public_phone_rate_limit(p_phone_fingerprint text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_now timestamptz:=pg_catalog.clock_timestamp(); v_window timestamptz; v_count integer; v_bucket timestamptz;
  v_limit constant integer:=5; v_window_seconds constant integer:=600;
BEGIN
  IF p_phone_fingerprint IS NULL OR p_phone_fingerprint !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'Trusted phone fingerprint required.'; END IF;
  v_window:=pg_catalog.to_timestamp(pg_catalog.floor(extract(epoch FROM v_now)/v_window_seconds)*v_window_seconds);
  INSERT INTO booking_private.public_booking_phone_rate_limits AS b(phone_fingerprint,window_started_at,request_count,updated_at)
  VALUES(p_phone_fingerprint,v_window,1,v_now)
  ON CONFLICT(phone_fingerprint) DO UPDATE SET window_started_at=greatest(b.window_started_at,v_window),
    request_count=CASE WHEN b.window_started_at<v_window THEN 1 ELSE least(b.request_count+1,v_limit+1) END,updated_at=v_now
  RETURNING request_count,window_started_at INTO v_count,v_bucket;
  DELETE FROM booking_private.public_booking_phone_rate_limits stale WHERE stale.phone_fingerprint IN(
    SELECT x.phone_fingerprint FROM booking_private.public_booking_phone_rate_limits x WHERE x.updated_at<v_now-interval '1 day' ORDER BY x.updated_at LIMIT 128)
    AND stale.updated_at<v_now-interval '1 day';
  RETURN pg_catalog.jsonb_build_object('allowed',v_count<=v_limit,'retry_after_seconds',CASE WHEN v_count<=v_limit THEN 0
    ELSE greatest(1,pg_catalog.ceil(extract(epoch FROM (v_bucket+pg_catalog.make_interval(secs=>v_window_seconds)-pg_catalog.clock_timestamp())))::integer) END);
END;
$$;
REVOKE ALL ON FUNCTION public.booking_public_phone_rate_limit(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.booking_public_phone_rate_limit(text) TO service_role;

-- Server-only atomic booking for the later 3B gateway. It stores the submitted pet
-- and private alerts but returns no pet fields or alerts. The gateway must call the
-- IP limiter (091) and phone limiter above before this transaction.
CREATE OR REPLACE FUNCTION public.booking_public_request_pet_appointment(
  p_slug text,p_service_id uuid,p_resource_id uuid,p_local_date date,p_local_time time,
  p_customer_name text,p_customer_phone text,p_customer_email text,p_customer_note text,
  p_pet_name text,p_pet_species text,p_pet_breed text,p_pet_birth_date date,p_pet_size text,p_pet_coat text,
  p_pet_sex text,p_pet_is_neutered boolean,p_pet_general_notes text,p_pet_care_alerts text,p_grooming_style text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_store public.stores%ROWTYPE; v_settings public.booking_settings%ROWTYPE; v_quote jsonb;
  v_digits text; v_customer uuid; v_pet uuid; v_booking uuid; v_start timestamptz; v_end timestamptz;
  v_status text; v_deposit_status text;
BEGIN
  SELECT * INTO v_store FROM public.stores WHERE slug=lower(trim(coalesce(p_slug,''))) AND approval_status='approved' LIMIT 1;
  IF NOT FOUND OR NOT public.booking_store_module_enabled(v_store.id,'appointment') THEN RAISE EXCEPTION 'Estabelecimento não encontrado.'; END IF;
  SELECT * INTO v_settings FROM public.booking_settings WHERE store_id=v_store.id AND public_listing_enabled;
  IF NOT FOUND THEN RAISE EXCEPTION 'A agenda pública ainda não está ativa.'; END IF;
  IF length(trim(coalesce(p_customer_name,''))) NOT BETWEEN 1 AND 120 OR length(trim(coalesce(p_customer_phone,''))) NOT BETWEEN 8 AND 30
    OR length(coalesce(p_customer_email,''))>254 OR length(coalesce(p_customer_note,''))>1000
    OR length(trim(coalesce(p_pet_name,''))) NOT BETWEEN 1 AND 120 OR length(trim(coalesce(p_pet_species,''))) NOT BETWEEN 1 AND 60
    OR length(coalesce(p_pet_breed,''))>80 OR length(coalesce(p_pet_general_notes,''))>4000 OR length(coalesce(p_pet_care_alerts,''))>4000
    OR p_local_date IS NULL OR p_local_time IS NULL OR (p_pet_birth_date IS NOT NULL AND p_pet_birth_date>current_date) THEN
    RAISE EXCEPTION 'Dados do pedido de horário inválidos.';
  END IF;
  v_digits:=pg_catalog.regexp_replace(p_customer_phone,'[^0-9]','','g');
  IF length(v_digits) NOT BETWEEN 8 AND 15 THEN RAISE EXCEPTION 'Informe um telefone válido.'; END IF;
  IF nullif(trim(coalesce(p_customer_email,'')),'') IS NOT NULL AND p_customer_email !~* '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$' THEN RAISE EXCEPTION 'E-mail inválido.'; END IF;
  IF NOT public.booking_pet_option_is_allowed(v_store.id,'size',p_pet_size)
    OR NOT public.booking_pet_option_is_allowed(v_store.id,'coat',p_pet_coat)
    OR (p_grooming_style IS NOT NULL AND NOT public.booking_pet_option_is_allowed(v_store.id,'grooming_style',p_grooming_style)) THEN
    RAISE EXCEPTION 'Seleção de porte, pelagem ou tosa inválida.';
  END IF;
  v_quote:=public.booking_public_get_pet_service_quote(p_slug,p_service_id,p_pet_size,p_pet_coat,p_grooming_style);
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text||':phone:'||v_digits,0));
  IF EXISTS(SELECT 1 FROM public.booking_service_resources WHERE store_id=v_store.id AND service_id=p_service_id) AND p_resource_id IS NULL THEN
    RAISE EXCEPTION 'Escolha um profissional ou recurso para este serviço.';
  END IF;
  IF p_resource_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.booking_service_resources WHERE store_id=v_store.id AND service_id=p_service_id AND resource_id=p_resource_id) THEN
    RAISE EXCEPTION 'O recurso não está associado a este serviço.';
  END IF;
  IF p_resource_id IS NULL THEN PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text||':shared',0));
  ELSE PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store.id::text||':'||p_resource_id::text,0)); END IF;
  v_start:=(p_local_date+p_local_time) AT TIME ZONE v_settings.timezone;
  v_end:=v_start+make_interval(mins=>(v_quote->>'duration_minutes')::integer);
  IF NOT EXISTS(SELECT 1 FROM public.booking_public_list_pet_slots(p_slug,p_service_id,p_local_date,p_resource_id,p_pet_size,p_pet_coat,p_grooming_style) s
    WHERE s.slot_start=v_start AND s.resource_id IS NOT DISTINCT FROM p_resource_id) THEN
    RAISE EXCEPTION 'Esse horário acabou de ficar indisponível; escolha outro.';
  END IF;
  INSERT INTO public.booking_customers(store_id,display_name,phone,phone_digits,email)
  VALUES(v_store.id,trim(p_customer_name),trim(p_customer_phone),v_digits,nullif(trim(coalesce(p_customer_email,'')),''))
  ON CONFLICT(store_id,phone_digits) DO UPDATE SET display_name=excluded.display_name,phone=excluded.phone,
    email=coalesce(excluded.email,public.booking_customers.email),updated_at=now() RETURNING id INTO v_customer;
  IF (SELECT count(*) FROM public.service_bookings b WHERE b.store_id=v_store.id AND b.customer_id=v_customer AND b.created_at>now()-interval '10 minutes')>=3 THEN
    RAISE EXCEPTION 'Muitos pedidos de horário em sequência; fale diretamente com o estabelecimento.';
  END IF;
  INSERT INTO public.booking_pets(store_id,customer_id,name,species,breed,birth_date,size_label,coat_type,sex,is_neutered,general_notes,care_alerts,is_active,updated_at)
  VALUES(v_store.id,v_customer,trim(p_pet_name),trim(p_pet_species),nullif(trim(coalesce(p_pet_breed,'')),''),p_pet_birth_date,
    nullif(trim(coalesce(p_pet_size,'')),''),nullif(trim(coalesce(p_pet_coat,'')),''),nullif(trim(coalesce(p_pet_sex,'')),''),p_pet_is_neutered,
    nullif(trim(coalesce(p_pet_general_notes,'')),''),nullif(trim(coalesce(p_pet_care_alerts,'')),''),true,now()) RETURNING id INTO v_pet;
  INSERT INTO public.booking_pet_audit_events(store_id,pet_id,customer_id,actor_id,event_type,details)
  VALUES(v_store.id,v_pet,v_customer,NULL,'created_public',jsonb_build_object('source','public_booking','fields',jsonb_build_array('name','species','breed','birth_date','size_label','coat_type','sex','is_neutered','general_notes','care_alerts')));
  v_status:=CASE WHEN coalesce((v_quote->>'deposit_cents')::integer,0)>0 THEN 'awaiting_deposit' WHEN v_settings.require_manual_confirmation THEN 'requested' ELSE 'confirmed' END;
  v_deposit_status:=CASE WHEN coalesce((v_quote->>'deposit_cents')::integer,0)>0 THEN 'pending' ELSE 'not_required' END;
  INSERT INTO public.service_bookings(store_id,customer_id,service_id,resource_id,pet_id,booking_kind,starts_at,ends_at,status,deposit_status,
    service_name_snapshot,price_cents_snapshot,deposit_cents_snapshot,customer_note,expires_at,pet_breed_snapshot,pet_size_snapshot,pet_coat_snapshot,grooming_style_snapshot,service_duration_minutes_snapshot)
  VALUES(v_store.id,v_customer,p_service_id,p_resource_id,v_pet,'appointment',v_start,v_end,v_status,v_deposit_status,
    (SELECT s.name FROM public.booking_services s WHERE s.id=p_service_id AND s.store_id=v_store.id),
    (v_quote->>'price_cents')::integer,(v_quote->>'deposit_cents')::integer,nullif(trim(coalesce(p_customer_note,'')),''),now()+interval '30 minutes',
    nullif(trim(coalesce(p_pet_breed,'')),''),nullif(trim(coalesce(p_pet_size,'')),''),nullif(trim(coalesce(p_pet_coat,'')),''),
    nullif(trim(coalesce(p_grooming_style,'')),''),(v_quote->>'duration_minutes')::integer) RETURNING id INTO v_booking;
  INSERT INTO public.booking_audit_events(store_id,booking_id,event_type,to_status,details)
  VALUES(v_store.id,v_booking,'requested',v_status,jsonb_build_object('public_request',true,'resource_id',p_resource_id,'pet_id',v_pet));
  RETURN jsonb_build_object('booking_id',v_booking,'status',v_status,'message','Pedido enviado; aguarde a confirmação do estabelecimento.');
END;
$$;
REVOKE ALL ON FUNCTION public.booking_public_request_pet_appointment(text,uuid,uuid,date,time,text,text,text,text,text,text,text,date,text,text,text,boolean,text,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.booking_public_request_pet_appointment(text,uuid,uuid,date,time,text,text,text,text,text,text,text,date,text,text,text,boolean,text,text,text) TO service_role;
