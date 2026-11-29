-- Stage 2 draft: authenticated, store-scoped RPCs for pet profile management.
-- Apply only to isolated TEST after 093_pet_profiles_stage1.draft.sql.
-- No UI, package/session debit, migration conversion, production execution, or deployment.

CREATE OR REPLACE FUNCTION public.booking_pet_admin_save(
  p_store_id uuid,
  p_pet_id uuid,
  p_customer_id uuid,
  p_name text,
  p_species text,
  p_size_label text,
  p_care_alerts text,
  p_is_active boolean DEFAULT true
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_pet_id uuid;
  v_existing public.booking_pets%ROWTYPE;
  v_fields text[] := ARRAY[]::text[];
BEGIN
  IF auth.uid() IS NULL
     OR NOT public.is_store_admin(p_store_id)
     OR NOT public.booking_store_module_enabled(p_store_id,'appointment') THEN
    RAISE EXCEPTION 'Acesso restrito à equipe autorizada da loja com agenda.';
  END IF;

  IF p_customer_id IS NULL
     OR length(trim(coalesce(p_name,''))) NOT BETWEEN 1 AND 120
     OR length(trim(coalesce(p_species,''))) NOT BETWEEN 1 AND 60
     OR (p_size_label IS NOT NULL AND length(trim(p_size_label)) NOT BETWEEN 1 AND 40)
     OR length(coalesce(p_care_alerts,'')) > 4000 THEN
    RAISE EXCEPTION 'Dados do pet inválidos.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.booking_customers c
    WHERE c.id=p_customer_id AND c.store_id=p_store_id
  ) THEN
    RAISE EXCEPTION 'Tutor não encontrado nesta loja.';
  END IF;

  IF p_pet_id IS NULL THEN
    INSERT INTO public.booking_pets(
      store_id,customer_id,name,species,size_label,care_alerts,is_active,updated_at
    ) VALUES (
      p_store_id,p_customer_id,trim(p_name),trim(p_species),nullif(trim(coalesce(p_size_label,'')),''),
      nullif(trim(coalesce(p_care_alerts,'')),''),coalesce(p_is_active,true),now()
    ) RETURNING id INTO v_pet_id;

    INSERT INTO public.booking_pet_audit_events(
      store_id,pet_id,customer_id,actor_id,event_type,details
    ) VALUES (
      p_store_id,v_pet_id,p_customer_id,auth.uid(),'created',
      jsonb_build_object('fields',jsonb_build_array('name','species','size_label','care_alerts','is_active'))
    );
    RETURN v_pet_id;
  END IF;

  SELECT * INTO v_existing
  FROM public.booking_pets p
  WHERE p.id=p_pet_id AND p.store_id=p_store_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pet não encontrado nesta loja.';
  END IF;
  IF v_existing.customer_id IS DISTINCT FROM p_customer_id THEN
    RAISE EXCEPTION 'O tutor responsável pelo pet não pode ser trocado por esta operação.';
  END IF;

  IF v_existing.name IS DISTINCT FROM trim(p_name) THEN v_fields:=array_append(v_fields,'name'); END IF;
  IF v_existing.species IS DISTINCT FROM trim(p_species) THEN v_fields:=array_append(v_fields,'species'); END IF;
  IF v_existing.size_label IS DISTINCT FROM nullif(trim(coalesce(p_size_label,'')),'') THEN v_fields:=array_append(v_fields,'size_label'); END IF;
  IF v_existing.care_alerts IS DISTINCT FROM nullif(trim(coalesce(p_care_alerts,'')),'') THEN v_fields:=array_append(v_fields,'care_alerts'); END IF;
  IF v_existing.is_active IS DISTINCT FROM coalesce(p_is_active,true) THEN v_fields:=array_append(v_fields,'is_active'); END IF;

  UPDATE public.booking_pets SET
    name=trim(p_name),
    species=trim(p_species),
    size_label=nullif(trim(coalesce(p_size_label,'')),''),
    care_alerts=nullif(trim(coalesce(p_care_alerts,'')),''),
    is_active=coalesce(p_is_active,true),
    updated_at=now()
  WHERE id=p_pet_id AND store_id=p_store_id;

  IF cardinality(v_fields)>0 THEN
    INSERT INTO public.booking_pet_audit_events(
      store_id,pet_id,customer_id,actor_id,event_type,details
    ) VALUES (
      p_store_id,p_pet_id,p_customer_id,auth.uid(),'updated',
      jsonb_build_object('fields',to_jsonb(v_fields))
    );
  END IF;
  RETURN p_pet_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.booking_pet_admin_list(
  p_store_id uuid,
  p_customer_id uuid DEFAULT NULL,
  p_include_inactive boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR NOT public.is_store_admin(p_store_id)
     OR NOT public.booking_store_module_enabled(p_store_id,'appointment') THEN
    RAISE EXCEPTION 'Acesso restrito à equipe autorizada da loja com agenda.';
  END IF;
  IF p_customer_id IS NOT NULL AND NOT EXISTS(
    SELECT 1 FROM public.booking_customers c
    WHERE c.id=p_customer_id AND c.store_id=p_store_id
  ) THEN
    RAISE EXCEPTION 'Tutor não encontrado nesta loja.';
  END IF;

  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
      'id',p.id,'customer_id',p.customer_id,'name',p.name,'species',p.species,
      'size_label',p.size_label,'care_alerts',p.care_alerts,'is_active',p.is_active,
      'created_at',p.created_at,'updated_at',p.updated_at
    ) ORDER BY lower(p.name),p.id)
    FROM public.booking_pets p
    WHERE p.store_id=p_store_id
      AND (p_customer_id IS NULL OR p.customer_id=p_customer_id)
      AND (coalesce(p_include_inactive,false) OR p.is_active)
  ),'[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.booking_pet_admin_get(
  p_store_id uuid,
  p_pet_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_pet public.booking_pets%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL
     OR NOT public.is_store_admin(p_store_id)
     OR NOT public.booking_store_module_enabled(p_store_id,'appointment') THEN
    RAISE EXCEPTION 'Acesso restrito à equipe autorizada da loja com agenda.';
  END IF;

  SELECT * INTO v_pet
  FROM public.booking_pets p
  WHERE p.id=p_pet_id AND p.store_id=p_store_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pet não encontrado nesta loja.';
  END IF;

  RETURN jsonb_build_object(
    'id',v_pet.id,'store_id',v_pet.store_id,'customer_id',v_pet.customer_id,
    'name',v_pet.name,'species',v_pet.species,'size_label',v_pet.size_label,
    'care_alerts',v_pet.care_alerts,'is_active',v_pet.is_active,
    'created_at',v_pet.created_at,'updated_at',v_pet.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.booking_pet_admin_save(uuid,uuid,uuid,text,text,text,text,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.booking_pet_admin_list(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.booking_pet_admin_get(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.booking_pet_admin_save(uuid,uuid,uuid,text,text,text,text,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.booking_pet_admin_list(uuid,uuid,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.booking_pet_admin_get(uuid,uuid) TO authenticated;
