-- Add explicit business-model entitlements to regional packages, grants and partner sublicenses.
-- Existing records are catalog-only by default; no customer, price, grant, or payment is seeded.

ALTER TABLE public.regional_package_templates
  ADD COLUMN IF NOT EXISTS business_models text[] NOT NULL DEFAULT ARRAY['catalog']::text[];
ALTER TABLE public.regional_master_grants
  ADD COLUMN IF NOT EXISTS business_models text[] NOT NULL DEFAULT ARRAY['catalog']::text[];

ALTER TABLE public.regional_package_templates
  DROP CONSTRAINT IF EXISTS regional_package_templates_business_models_check;
ALTER TABLE public.regional_package_templates
  ADD CONSTRAINT regional_package_templates_business_models_check CHECK (
    cardinality(business_models)>0
    AND business_models <@ ARRAY['catalog','catalog_appointments','salon','hospitality']::text[]
  );
ALTER TABLE public.regional_master_grants
  DROP CONSTRAINT IF EXISTS regional_master_grants_business_models_check;
ALTER TABLE public.regional_master_grants
  ADD CONSTRAINT regional_master_grants_business_models_check CHECK (
    cardinality(business_models)>0
    AND business_models <@ ARRAY['catalog','catalog_appointments','salon','hospitality']::text[]
  );

-- Owner-only package management with business-model snapshot. The existing RPC remains compatible.
CREATE OR REPLACE FUNCTION public.owner_list_regional_package_templates_with_business_models()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_base jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Acesso restrito ao dono da plataforma.'; END IF;
  v_base:=public.owner_list_regional_package_templates_with_banner_addon();
  RETURN COALESCE((
    SELECT jsonb_agg(item || jsonb_build_object('business_models',p.business_models) ORDER BY p.updated_at DESC)
    FROM jsonb_array_elements(COALESCE(v_base,'[]'::jsonb)) item
    JOIN public.regional_package_templates p ON p.id=(item->>'id')::uuid
  ),'[]'::jsonb);
END; $$;
REVOKE ALL ON FUNCTION public.owner_list_regional_package_templates_with_business_models() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_list_regional_package_templates_with_business_models() TO authenticated;

CREATE OR REPLACE FUNCTION public.owner_save_regional_package_with_business_models(
  p_package_id uuid,p_name text,p_description text,p_capabilities text[],p_default_store_license_quota integer,p_note text,
  p_store_banner_addon_price numeric,p_business_models text[]
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_result jsonb; v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Somente o dono da plataforma pode gerenciar pacotes.'; END IF;
  IF p_business_models IS NULL OR cardinality(p_business_models)=0
     OR cardinality(p_business_models)<>(SELECT count(DISTINCT x) FROM unnest(p_business_models) x)
     OR NOT (p_business_models <@ ARRAY['catalog','catalog_appointments','salon','hospitality']::text[]) THEN
    RAISE EXCEPTION 'Selecione pelo menos um ramo válido.';
  END IF;
  v_result:=public.owner_save_regional_package_with_banner_addon(
    p_package_id,p_name,p_description,p_capabilities,p_default_store_license_quota,p_note,p_store_banner_addon_price
  );
  v_id:=(v_result->>'package_id')::uuid;
  UPDATE public.regional_package_templates SET business_models=p_business_models,updated_by=auth.uid(),updated_at=now() WHERE id=v_id;
  RETURN v_result || jsonb_build_object('business_models',p_business_models);
END; $$;
REVOKE ALL ON FUNCTION public.owner_save_regional_package_with_business_models(uuid,text,text,text[],integer,text,numeric,text[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_save_regional_package_with_business_models(uuid,text,text,text[],integer,text,numeric,text[]) TO authenticated;

-- Prevent changing a package so existing stores or reserved child entitlements lose their branch.
CREATE OR REPLACE FUNCTION public.owner_create_regional_grant_from_package_with_business_models(
  p_email text,p_package_id uuid,p_store_license_quota integer,p_note text,
  p_include_store_banner_addon boolean,p_addon_payment_received boolean
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_package public.regional_package_templates%rowtype; v_result jsonb; v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Somente o dono da plataforma pode criar uma delegação.'; END IF;
  SELECT * INTO v_package FROM public.regional_package_templates WHERE id=p_package_id AND is_active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Escolha um pacote ativo.'; END IF;
  v_result:=public.owner_create_regional_grant_from_package_with_banner_addon(
    p_email,p_package_id,p_store_license_quota,p_note,p_include_store_banner_addon,p_addon_payment_received
  );
  v_id:=(v_result->>'grant_id')::uuid;
  UPDATE public.regional_master_grants SET business_models=v_package.business_models WHERE id=v_id;
  RETURN v_result || jsonb_build_object('business_models',v_package.business_models);
END; $$;
REVOKE ALL ON FUNCTION public.owner_create_regional_grant_from_package_with_business_models(text,uuid,integer,text,boolean,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_create_regional_grant_from_package_with_business_models(text,uuid,integer,text,boolean,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.owner_assign_regional_package_with_business_models(
  p_grant_id uuid,p_package_id uuid,p_store_license_quota integer,p_note text,
  p_include_store_banner_addon boolean,p_addon_payment_received boolean
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_package public.regional_package_templates%rowtype; v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Somente o dono da plataforma pode alterar o pacote da delegação.'; END IF;
  SELECT * INTO v_package FROM public.regional_package_templates WHERE id=p_package_id AND is_active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Escolha um pacote ativo.'; END IF;
  IF EXISTS (
    SELECT 1 FROM public.regional_store_licenses l JOIN public.stores s ON s.id=l.store_id
    WHERE l.grant_id=p_grant_id AND NOT (s.business_model=ANY(v_package.business_models))
  ) THEN RAISE EXCEPTION 'O novo pacote não cobre o ramo de uma loja já vinculada.'; END IF;
  IF EXISTS (
    SELECT 1 FROM public.regional_master_grants c
    WHERE c.parent_grant_id=p_grant_id AND NOT (c.business_models <@ v_package.business_models)
  ) THEN RAISE EXCEPTION 'O novo pacote removeria ramos já reservados para parceiros.'; END IF;
  v_result:=public.owner_assign_regional_package_with_banner_addon(
    p_grant_id,p_package_id,p_store_license_quota,p_note,p_include_store_banner_addon,p_addon_payment_received
  );
  UPDATE public.regional_master_grants SET business_models=v_package.business_models WHERE id=p_grant_id;
  RETURN v_result || jsonb_build_object('business_models',v_package.business_models);
END; $$;
REVOKE ALL ON FUNCTION public.owner_assign_regional_package_with_business_models(uuid,uuid,integer,text,boolean,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_assign_regional_package_with_business_models(uuid,uuid,integer,text,boolean,boolean) TO authenticated;

-- Replace the legacy distributor endpoint as well: it remains catalog-only and
-- cannot bypass the parent's new business-model allowlist.
CREATE OR REPLACE FUNCTION public.client_create_partner_store_grant_with_business_models(
  p_parent_grant_id uuid,p_email text,p_store_license_quota integer,p_business_models text[]
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_parent public.regional_master_grants%rowtype; v_child_user uuid; v_email text; v_id uuid; v_remaining integer;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RAISE EXCEPTION 'Acesso indisponível.'; END IF;
  IF p_parent_grant_id IS NULL OR p_email IS NULL OR length(trim(p_email)) NOT BETWEEN 5 AND 320
     OR p_store_license_quota IS NULL OR p_store_license_quota<1
     OR p_business_models IS NULL OR cardinality(p_business_models)=0
     OR cardinality(p_business_models)<>(SELECT count(DISTINCT x) FROM unnest(p_business_models) x)
     OR NOT (p_business_models <@ ARRAY['catalog','catalog_appointments','salon','hospitality']::text[]) THEN
    RAISE EXCEPTION 'Informe uma conta existente, quota positiva e pelo menos um ramo válido.';
  END IF;
  SELECT * INTO v_parent FROM public.regional_master_grants
    WHERE id=p_parent_grant_id AND regional_user_id=auth.uid() AND parent_grant_id IS NULL FOR UPDATE;
  IF NOT FOUND OR v_parent.status<>'active' OR NOT ('catalog_store'=ANY(v_parent.capabilities))
     OR NOT ('catalog_sublicense'=ANY(v_parent.capabilities))
     OR NOT (p_business_models <@ v_parent.business_models) THEN
    RAISE EXCEPTION 'A licença principal não autoriza distribuir todos os ramos selecionados.';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.regional_master_regions r WHERE r.grant_id=v_parent.id) THEN
    RAISE EXCEPTION 'A região autorizada da licença principal não está definida.';
  END IF;
  SELECT u.id,lower(u.email) INTO v_child_user,v_email FROM auth.users u
    WHERE lower(u.email)=lower(trim(p_email)) AND u.email_confirmed_at IS NOT NULL LIMIT 1;
  IF v_child_user IS NULL THEN RAISE EXCEPTION 'A conta ainda não existe ou não confirmou este e-mail. Nenhum convite foi enviado.'; END IF;
  IF v_child_user=auth.uid() OR EXISTS(SELECT 1 FROM public.regional_master_grants g WHERE g.regional_user_id=v_child_user) THEN
    RAISE EXCEPTION 'A conta informada já possui uma licença regional ou é a própria conta distribuidora.';
  END IF;
  v_remaining:=public.regional_parent_remaining(v_parent.id);
  IF p_store_license_quota>v_remaining THEN RAISE EXCEPTION 'Quota excede o saldo disponível (% licenças).',v_remaining; END IF;
  INSERT INTO public.regional_master_grants
    (regional_user_id,regional_email,capabilities,store_license_quota,stores_consumed,status,created_by,
     package_template_id,package_name_snapshot,parent_grant_id,note,business_models)
  VALUES(v_child_user,v_email,ARRAY['catalog_store']::text[],p_store_license_quota,0,'pending_payment',auth.uid(),
     v_parent.package_template_id,v_parent.package_name_snapshot,v_parent.id,
     'Distribuição pelo cliente regional; aguarda confirmação manual do distribuidor.',p_business_models)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('grant_id',v_id,'status','pending_payment','regional_email',v_email,
    'store_license_quota',p_store_license_quota,'capabilities',ARRAY['catalog_store']::text[],
    'business_models',p_business_models,'region_inherited',true);
END; $$;
REVOKE ALL ON FUNCTION public.client_create_partner_store_grant_with_business_models(uuid,text,integer,text[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.client_create_partner_store_grant_with_business_models(uuid,text,integer,text[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.client_create_partner_store_grant(
  p_parent_grant_id uuid,p_email text,p_store_license_quota integer
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN public.client_create_partner_store_grant_with_business_models(p_parent_grant_id,p_email,p_store_license_quota,ARRAY['catalog']::text[]);
END; $$;
REVOKE ALL ON FUNCTION public.client_create_partner_store_grant(uuid,text,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.client_create_partner_store_grant(uuid,text,integer) TO authenticated;

-- Preserve the old endpoint as catalog-only. It cannot bypass a salon/lodging-only entitlement.
CREATE OR REPLACE FUNCTION public.regional_master_create_store(
  p_grant_id uuid,p_name text,p_slug text,p_phone text,p_latitude double precision,p_longitude double precision
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN public.regional_master_create_store_with_business_model(
    p_grant_id,'catalog',p_name,p_slug,p_phone,p_latitude,p_longitude
  );
END; $$;
REVOKE ALL ON FUNCTION public.regional_master_create_store(uuid,text,text,text,double precision,double precision) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.regional_master_create_store(uuid,text,text,text,double precision,double precision) TO authenticated;

CREATE OR REPLACE FUNCTION public.regional_master_create_store_with_business_model(
  p_grant_id uuid,p_business_model text,p_name text,p_slug text,p_phone text,p_latitude double precision,p_longitude double precision
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_grant public.regional_master_grants%rowtype; v_root public.regional_master_grants%rowtype;
  v_region public.regional_master_regions%rowtype; v_store_id uuid; v_create_token uuid; v_remaining integer;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RAISE EXCEPTION 'Entre em uma conta licenciada para cadastrar loja.'; END IF;
  IF p_business_model IS NULL OR p_business_model NOT IN ('catalog','catalog_appointments','salon','hospitality') THEN
    RAISE EXCEPTION 'Escolha um ramo válido.';
  END IF;
  SELECT * INTO v_grant FROM public.regional_master_grants WHERE id=p_grant_id AND regional_user_id=auth.uid();
  IF NOT FOUND OR v_grant.status<>'active' OR NOT ('catalog_store'=ANY(v_grant.capabilities)) OR NOT (p_business_model=ANY(v_grant.business_models)) THEN
    RAISE EXCEPTION 'Licença ativa não autoriza o ramo selecionado.';
  END IF;
  IF v_grant.parent_grant_id IS NULL THEN
    SELECT * INTO v_root FROM public.regional_master_grants WHERE id=v_grant.id AND status='active' FOR UPDATE;
    v_grant:=v_root;
    IF NOT (p_business_model=ANY(v_grant.business_models)) THEN RAISE EXCEPTION 'O ramo deixou de estar autorizado nesta licença.'; END IF;
    v_remaining:=public.regional_parent_remaining(v_root.id);
    IF v_remaining<1 THEN RAISE EXCEPTION 'Quota de lojas esgotada ou reservada para parceiros.'; END IF;
    SELECT * INTO v_region FROM public.regional_master_regions WHERE grant_id=v_root.id;
  ELSE
    SELECT * INTO v_root FROM public.regional_master_grants WHERE id=v_grant.parent_grant_id FOR UPDATE;
    IF NOT FOUND OR v_root.status<>'active' OR NOT ('catalog_sublicense'=ANY(v_root.capabilities)) OR NOT (p_business_model=ANY(v_root.business_models)) THEN
      RAISE EXCEPTION 'A licença principal não autoriza este ramo ou está indisponível.';
    END IF;
    SELECT * INTO v_grant FROM public.regional_master_grants WHERE id=p_grant_id AND regional_user_id=auth.uid() FOR UPDATE;
    IF NOT FOUND OR v_grant.status<>'active' OR v_grant.parent_grant_id<>v_root.id
       OR v_grant.capabilities IS DISTINCT FROM ARRAY['catalog_store']::text[]
       OR NOT (p_business_model=ANY(v_grant.business_models))
       OR v_grant.stores_consumed>=v_grant.store_license_quota THEN
      RAISE EXCEPTION 'Quota da licença do parceiro esgotada ou ramo/licença inativa.';
    END IF;
    SELECT * INTO v_region FROM public.regional_master_regions WHERE grant_id=v_root.id;
  END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'A região da licença principal ainda não foi delimitada.'; END IF;
  IF NOT public.regional_point_inside_boundary(p_latitude,p_longitude,v_region.boundary_type,v_region.center_latitude,
      v_region.center_longitude,v_region.radius_meters,v_region.polygon_lat_lon) THEN
    RAISE EXCEPTION 'O ponto informado fica fora da região autorizada da licença principal.';
  END IF;
  IF coalesce(length(trim(p_name)),0)=0 OR length(trim(p_name))>120 THEN RAISE EXCEPTION 'Informe um nome válido para a loja.'; END IF;
  IF p_slug IS NULL OR coalesce(length(trim(p_slug)),0)=0 OR length(trim(p_slug))>80 OR trim(p_slug) ~ '[^a-z0-9-]'
     OR left(trim(p_slug),1)='-' OR right(trim(p_slug),1)='-' OR position('--' in trim(p_slug))>0 THEN
    RAISE EXCEPTION 'Use letras minúsculas, números e hífens no endereço.';
  END IF;
  v_store_id:=pg_catalog.gen_random_uuid();
  v_create_token:=pg_catalog.gen_random_uuid();
  UPDATE public.regional_master_grants SET stores_consumed=stores_consumed+1 WHERE id=v_grant.id;
  INSERT INTO regional_private.store_create_contexts(token,backend_pid,transaction_id,grant_id,owner_user_id,store_id)
    VALUES(v_create_token,pg_catalog.pg_backend_pid(),pg_catalog.txid_current(),v_grant.id,auth.uid(),v_store_id);
  PERFORM pg_catalog.set_config('app.regional_store_create_token',v_create_token::text,true);
  INSERT INTO public.stores(id,name,slug,phone,owner_user_id,is_published,approval_status,business_model)
    VALUES(v_store_id,trim(p_name),lower(trim(p_slug)),nullif(trim(p_phone),''),auth.uid(),false,'payment_pending',p_business_model);
  PERFORM pg_catalog.set_config('app.regional_store_create_token','',true);
  INSERT INTO public.regional_store_licenses(grant_id,store_id,license_kind,status)
    VALUES(v_grant.id,v_store_id,'base_store','pending_store_approval');
  INSERT INTO public.store_locations(store_id,latitude,longitude) VALUES(v_store_id,p_latitude,p_longitude);
  RETURN jsonb_build_object('store_id',v_store_id,'license_status','pending_store_approval',
    'business_model',p_business_model,'stores_consumed',v_grant.stores_consumed+1,
    'remaining',greatest(0,v_grant.store_license_quota-v_grant.stores_consumed-1),'parent_grant_id',v_grant.parent_grant_id);
END; $$;
REVOKE ALL ON FUNCTION public.regional_master_create_store_with_business_model(uuid,text,text,text,text,double precision,double precision) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.regional_master_create_store_with_business_model(uuid,text,text,text,text,double precision,double precision) TO authenticated;

-- The single-use store creation trigger also checks the exact branch snapshot,
-- so a forged context or direct INSERT cannot create a different business model.
CREATE OR REPLACE FUNCTION public.guard_regional_store_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_token uuid; v_grant uuid;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RETURN NEW; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.regional_master_grants g WHERE g.regional_user_id=auth.uid()) THEN RETURN NEW; END IF;
  BEGIN v_token:=nullif(current_setting('app.regional_store_create_token',true),'')::uuid;
  EXCEPTION WHEN OTHERS THEN v_token:=NULL; END;
  DELETE FROM regional_private.store_create_contexts c
  USING public.regional_master_grants g
  LEFT JOIN public.regional_master_grants p ON p.id=g.parent_grant_id
  WHERE c.token=v_token AND c.backend_pid=pg_catalog.pg_backend_pid()
    AND c.transaction_id=pg_catalog.txid_current() AND c.owner_user_id=auth.uid()
    AND c.store_id=NEW.id AND c.grant_id=g.id AND g.regional_user_id=auth.uid()
    AND g.status='active' AND 'catalog_store'=ANY(g.capabilities)
    AND NEW.business_model=ANY(g.business_models)
    AND g.stores_consumed<=g.store_license_quota
    AND (g.parent_grant_id IS NULL OR (p.status='active' AND 'catalog_sublicense'=ANY(p.capabilities)))
  RETURNING c.grant_id INTO v_grant;
  IF NOT FOUND OR NEW.owner_user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'A conta regional não tem direito ao ramo ou a loja não foi criada pelo fluxo autorizado.';
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.guard_regional_store_insert() FROM PUBLIC,anon,authenticated;

-- Future administrator edits must also respect the license's branch snapshot.
CREATE OR REPLACE FUNCTION public.guard_regional_store_business_model_entitlement()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_models text[];
BEGIN
  IF TG_OP='UPDATE' AND NEW.business_model IS NOT DISTINCT FROM OLD.business_model THEN RETURN NEW; END IF;
  SELECT g.business_models INTO v_models
  FROM public.regional_store_licenses l
  JOIN public.regional_master_grants g ON g.id=l.grant_id
  WHERE l.store_id=NEW.id LIMIT 1;
  IF v_models IS NOT NULL AND NOT (NEW.business_model=ANY(v_models)) THEN
    RAISE EXCEPTION 'A licença desta loja não autoriza a atuação selecionada.';
  END IF;
  RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS guard_regional_store_business_model_entitlement ON public.stores;
CREATE TRIGGER guard_regional_store_business_model_entitlement BEFORE UPDATE OF business_model ON public.stores
FOR EACH ROW EXECUTE FUNCTION public.guard_regional_store_business_model_entitlement();
REVOKE ALL ON FUNCTION public.guard_regional_store_business_model_entitlement() FROM PUBLIC,anon,authenticated;

-- Include the package branch snapshot in owner and distributor listings.
CREATE OR REPLACE FUNCTION public.owner_list_regional_grants_with_business_models()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_base jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_platform_admin() THEN RAISE EXCEPTION 'Acesso restrito ao dono da plataforma.'; END IF;
  v_base:=public.owner_list_regional_grants_with_banner_addon();
  RETURN COALESCE((SELECT jsonb_agg(item || jsonb_build_object('business_models',g.business_models) ORDER BY g.created_at DESC)
    FROM jsonb_array_elements(COALESCE(v_base,'[]'::jsonb)) item
    JOIN public.regional_master_grants g ON g.id=(item->>'id')::uuid),'[]'::jsonb);
END; $$;
REVOKE ALL ON FUNCTION public.owner_list_regional_grants_with_business_models() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owner_list_regional_grants_with_business_models() TO authenticated;

CREATE OR REPLACE FUNCTION public.client_list_partner_store_grants_with_business_models()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_base jsonb;
BEGIN
  IF auth.uid() IS NULL OR public.is_platform_admin() THEN RAISE EXCEPTION 'Acesso indisponível.'; END IF;
  v_base:=public.client_list_partner_store_grants();
  RETURN COALESCE((SELECT jsonb_agg(root || jsonb_build_object(
    'business_models',g.business_models,
    'children',COALESCE((SELECT jsonb_agg(child || jsonb_build_object('business_models',c.business_models) ORDER BY c.created_at DESC)
      FROM jsonb_array_elements(root->'children') child JOIN public.regional_master_grants c ON c.id=(child->>'grant_id')::uuid),'[]'::jsonb)
  ) ORDER BY g.created_at DESC) FROM jsonb_array_elements(COALESCE(v_base,'[]'::jsonb)) root
  JOIN public.regional_master_grants g ON g.id=(root->>'grant_id')::uuid),'[]'::jsonb);
END; $$;
REVOKE ALL ON FUNCTION public.client_list_partner_store_grants_with_business_models() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.client_list_partner_store_grants_with_business_models() TO authenticated;

-- Return each customer's permitted models to the regional panel without trusting frontend state.
CREATE OR REPLACE FUNCTION public.get_regional_master_scope_with_business_models()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_base jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre para consultar as delegações.'; END IF;
  v_base:=public.get_regional_master_scope();
  RETURN COALESCE((SELECT jsonb_agg(item || jsonb_build_object('business_models',g.business_models) ORDER BY g.created_at)
    FROM jsonb_array_elements(COALESCE(v_base,'[]'::jsonb)) item
    JOIN public.regional_master_grants g ON g.id=(item->>'id')::uuid),'[]'::jsonb);
END; $$;
REVOKE ALL ON FUNCTION public.get_regional_master_scope_with_business_models() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_regional_master_scope_with_business_models() TO authenticated;

-- Keep lower-level legacy write RPCs private; authenticated owners use the new
-- wrappers that snapshot and validate business-model entitlements.
REVOKE ALL ON FUNCTION public.owner_save_regional_package(uuid,text,text,text[],integer,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.owner_save_regional_package_with_banner_addon(uuid,text,text,text[],integer,text,numeric) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.owner_create_regional_grant_from_package(text,uuid,integer,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.owner_create_regional_grant_from_package_with_banner_addon(text,uuid,integer,text,boolean,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.owner_assign_regional_package(uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.owner_assign_regional_package_with_banner_addon(uuid,uuid,integer,text,boolean,boolean) FROM PUBLIC,anon,authenticated;
